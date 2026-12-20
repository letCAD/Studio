import AppKit
import Code2CADCore
import Combine
import SwiftUI

// One window's model: which model of the folder is open, its sizes, the code being typed, and what is shown
@MainActor
final class Workspace: ObservableObject {
    struct Draft { var base, text: String }  // typed and not saved yet, from the file as it was

    let folder: URL  // what was opened: a model, or a folder holding several
    @Published private(set) var engine: Engine?
    @Published private(set) var choices: [Folder] = []  // the models, when the folder holds several
    @Published private(set) var problem: String?  // nothing to open here
    @Published var values: [String: Double] = [:]
    @Published var sliding = false
    @Published var file: String?  // shown in the editor
    @Published private(set) var drafts: [String: Draft] = [:]
    @Published var hidden: Set<String> = []
    @Published var selected: String?
    @Published var showCode = true
    @Published private(set) var resetToken = 0
    @Published private(set) var exporting = false
    @Published var notice: String?

    private var forward: AnyCancellable?
    private var asked: [String: Double]?  // sizes sent to build and not shown yet: older reports don't move the sliders back

    init(folder: URL) {
        self.folder = folder.standardizedFileURL
    }

    // finds the model in the folder, as c2c does: reading Package.swift runs `swift package`, so not on the main thread
    func locate() {
        guard engine == nil, choices.isEmpty, problem == nil else { return }
        let folder = folder
        Task.detached {
            var found: URL?, several: [Folder] = [], problem: String?
            do {
                found = try Project.locate(folder)?.folder
                if found == nil { problem = "No Swift package with a model in or above \(folder.path)" }
            } catch {
                if let tree = modelTree(folder) { several = models(in: tree) } else { problem = "\(error)" }
            }
            // a folder above several models, like the package's: offered as a list, as the browser's tree does
            if found == nil, problem != nil, let tree = modelTree(folder) { (several, problem) = (models(in: tree), nil) }
            await MainActor.run { [several, problem, found] in
                if let found { self.open(found) } else { (self.choices, self.problem) = (several, problem) }
            }
        }
    }

    func open(_ model: URL) {
        engine?.stop()
        let engine = Engine(project: model)
        forward = engine.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        self.engine = engine
        drafts = [:]
        file = nil
        hidden = []
        engine.start()
        Running.add(engine)
    }

    func stop() {
        engine?.stop()
        if let engine { Running.remove(engine) }
    }

    var name: String { engine?.name ?? folder.lastPathComponent }

    // MARK: - sizes

    // the report's sizes, unless a slider is held
    func reportChanged() {
        guard let report = engine?.report, !sliding else { return }
        let built = Dictionary(report.values.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
        if let asked, asked != built { return }
        asked = nil
        values = built
        if file == nil { file = engine?.files.first { $0.name.hasPrefix("Model") }?.name ?? engine?.files.first?.name }
    }

    func set(_ key: String, _ value: Double, done: Bool) {
        values[key] = value
        asked = values
        engine?.build(values, now: done)
    }

    // a slider held, then let go: its last value is built at once, and the report's sizes are shown again after
    func slide(_ held: Bool) {
        sliding = held
        if !held { asked = values; engine?.build(values, now: true) }
    }

    func rebuild() { asked = values; engine?.build(values, now: true) }

    func resetCamera() { resetToken += 1 }

    // MARK: - code

    func text(_ name: String) -> String {
        drafts[name]?.text ?? engine?.files.first { $0.name == name }?.text ?? ""
    }

    func edit(_ name: String, _ text: String) {
        guard let saved = engine?.files.first(where: { $0.name == name })?.text else { return }
        let base = drafts[name]?.base ?? saved
        drafts[name] = text == base ? nil : Draft(base: base, text: text)
    }

    var unsaved: Bool { !drafts.isEmpty }

    // ⌘S: every file typed in; the server compiles the code and rebuilds, as when it's saved from another editor
    func save() {
        guard let engine else { return }
        let drafts = drafts
        asked = nil  // the code may change the sizes: show what it builds
        Task {
            for (name, draft) in drafts {
                if await engine.save(name, old: draft.base, new: draft.text) {
                    if self.drafts[name]?.text == draft.text { self.drafts[name] = nil }
                } else {
                    notice = "\(name) changed on disk since you started typing. Copy your change, then reopen the file."
                }
            }
        }
    }

    func revert() {
        if let file { drafts[file] = nil }
    }

    // MARK: - Mac integration

    func openInBrowser() {
        if let url = engine?.url { NSWorkspace.shared.open(url) }
    }

    func openInXcode() {
        guard let root = packageRoot(of: engine?.project ?? folder) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if let xcode = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
            NSWorkspace.shared.open([root.appendingPathComponent("Package.swift")], withApplicationAt: xcode, configuration: configuration)
        } else {
            NSWorkspace.shared.open(root.appendingPathComponent("Package.swift"))
        }
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([engine?.project ?? folder])
    }

    // every part as STL and STEP, with the checks: `c2c build` into a folder you choose, then shown in Finder
    func exportAll() {
        guard let model = engine?.project, let command = Paths.command, !exporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose a folder for the STL and STEP files"
        panel.directoryURL = model
        guard panel.runModal() == .OK, let out = panel.url else { return }
        exporting = true
        let values = values
        Task.detached {
            // the sizes shown, as a params file
            let params = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-export-\(UUID().uuidString).json")
            try? JSONEncoder().encode(values).write(to: params)
            let (status, output) = Self.run(command, ["build", model.path, out.path, "--params", params.path])
            try? FileManager.default.removeItem(at: params)
            await MainActor.run {
                self.exporting = false
                if status == 0 {
                    NSWorkspace.shared.activateFileViewerSelecting([out])
                } else {
                    self.notice = "Export: " + (output.split(separator: "\n").last { $0.contains("PROBLEMS") || $0.contains("FAILED") || $0.contains("error") }.map(String.init) ?? "c2c build failed")
                }
            }
        }
    }

    nonisolated private static func run(_ command: URL, _ arguments: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = command
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["CODE2CAD_HOME"] = environment["CODE2CAD_HOME"] ?? Paths.home.path
        environment["PATH"] = (environment["PATH"].map { $0 + ":" } ?? "") + "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return (1, "could not start c2c") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    // one part, from the exact model the viewer shows
    func export(_ part: Report.Part, step: Bool) {
        guard let engine, let base = engine.state?.base, let url = engine.url, engine.report?.draft == false else { return }
        let file = step ? part.file.replacingOccurrences(of: ".stl", with: ".step") : part.file
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(part.name).\(step ? "step" : "stl")"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        Task {
            guard let (data, response) = try? await URLSession.shared.data(from: url.appendingPathComponent(base + file)),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { notice = "Could not export \(part.name)"; return }
            do { try data.write(to: target, options: .atomic) } catch { notice = "Could not write \(target.path): \(error.localizedDescription)" }
        }
    }
}

// the c2c processes of open windows, stopped when the app quits
@MainActor
enum Running {
    private static var engines: [ObjectIdentifier: Engine] = [:]
    static func add(_ engine: Engine) { engines[ObjectIdentifier(engine)] = engine }
    static func remove(_ engine: Engine) { engines[ObjectIdentifier(engine)] = nil }
    static func stopAll() { engines.values.forEach { $0.stop() }; engines = [:] }
}
