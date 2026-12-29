import Code2CADCore
import Foundation
import enum LetCAD.Picking
import struct LetCAD.Material
import Thumbnails
#if canImport(Network)
import Network
#else
import Sockets
#endif

// where letCAD was when this was compiled, or in Studio's own checkout when that was on another computer, see ReadyExamples
func letCADSources(_ code2cad: URL) -> URL {
    FileManager.default.fileExists(atPath: Picking.sources.path) ? Picking.sources : code2cad.appendingPathComponent(".build/checkouts/letCAD/Sources/LetCAD")
}

// serves the viewer on this computer only, compiles saved code and rebuilds the model in child processes
final class Server<D: Design>: @unchecked Sendable {
    private struct State: Encodable {
        let building: String?
        let error: String?
        let base: String?
        let report: Report?
        let version: Int  // of what is shown and being built, for /changed
        let code: Double  // changes when a source file does
        let current: Bool  // the model shown was built from the code as it is now
        let steps: [Step]?
        let focus: [String]?
        let colors: [ColorMark]  // marked in the code, painted by the page over the report's colours
        var changes = false  // what each size changes is known already, so it can be asked while the model is built
        var testable = false  // the parts' exact files are there, so a test can run
        var simulating: Simulating?
        var tools = EdgeStep.words + ["hole", "move", "pull", "draw"]  // the shape tools it can write, so a newer page can say to restart
        var installing: String?  // the step of installing Gmsh and CalculiX
    }
    private struct Simulating: Encodable {
        let id: String  // of the test
        let step: String
        let answers: Int  // so far, the last of them in result.json; closer ones follow
    }
    // a step of the build under way, for the loader
    private struct Step: Encodable {
        let key, label: String
        var state = "pending"  // done, active or pending
        var done = 0, total = 0  // of the active step, when it has a count
        var elapsed: Double?
        var expected: Double?  // how long it took last time
    }
    // a draft with one size changed a little, to show on the page which surfaces it moves
    private struct Nudge {
        let turn: Int
        var waiting: [NWConnection]  // none for one that is found ahead
        let folder: URL
        var tries: [Nudged]  // left to try
        var by = 0.0  // how much more the size is in the one tried now
        var process: Process?
        var ready = false
    }
    private struct FocusRequest: Decodable {
        let parts: [String]?
    }
    private struct Source: Encodable {
        let name, text: String
        var git: GitLines?
    }
    // lines that differ from the last commit, counted from 1; deleted: the line the removed ones were after, 0 for the top
    private struct GitLines: Encodable {
        var added: [Int] = [], changed: [Int] = [], deleted: [Int] = []
        var hunks: [Hunk] = []
    }
    // one change: from line `at` (from 0), the file has `count` lines where the last commit had `old`
    private struct Hunk: Encodable {
        let at, count: Int
        var old: [String] = []
    }
    // a whole file typed in the viewer, saved only if the file still has `old`
    private struct TextEdit: Decodable {
        let file, old, new: String
    }
    // lines replaced in a file, only if they are still `remove`
    private struct LinesEdit: Decodable {
        let file: String
        let at: Int
        let remove, insert: [String]
    }

    private let root: URL
    private let port: UInt16
    private let queue = DispatchQueue(label: "code2cad.server")  // all state is used here only
    private let previews: URL
    private let sources: URL
    private let viewer: URL
    private let letCAD: URL  // the library's sources
    private var code: [String: Date] = [:]
    private var timer: DispatchSourceTimer?
    private var compiler: Process?
    private var waiting = false  // the next build needs the code that is being compiled
    private let ready: ReadyExamples.Example?  // this server is the program that has every example, and this one's code
    private let last: CompiledCode?  // what this program was made from, when the code has changed since
    private let hasProgram: Bool  // false until the first compile of a model that is shown from its prebuilt folder
    private var own: Bool  // the model's own program is compiled, which an example opened ready does without at first
    private var compiled = SizeCode([:])  // what the program was made from
    private var latest = SizeCode([:])
    private var codeError: String?
    private var values: [String: Double] = [:]  // sizes of the latest build
    private var shown: (base: String, folder: URL, date: Date)? { didSet { news.changed() } }
    private var movedCode: SizeCode?  // the code after a part was moved, until something else in it changes: the next move doesn't wait for the build
    private var shownSizes: [String: Double]?, builtSizes: [String: Double] = [:]  // every size of the model shown, nil when unknown, and of the one being built
    private var shownCurrent = true, building = true  // whether the model shown, and the one being built, are of the code as it is now
    private var child: Process?
    private var draft: (turn: Int, name: String, folder: URL, exact: URL, made: LiveCode?)?  // the one being built, whose program goes on to the exact model
    private lazy var news = News(queue)
    private var stage: String? { didSet { if stage != oldValue { news.changed() } } }  // code, draft, exact, or check: the exact model again, with the exact clash check
    private var isWatchingDraft = false
    private var checkAsked = false  // Check was pressed while the model was being built
    private var focus: Set<String>?  // build only these parts, while the page isolates them
    private var builtFocus: Set<String>?  // the focus of the builds under way and shown, fixed when they start
    private var buildFolder: URL?, buildLog: URL?  // where the builder writes its files, and its steps
    private var compileLog: URL?, compileStarted = Date(), compileSeconds: Double?
    private var timings: [String: [String: Double]] = [:]  // the last build's steps, by stage
    private var failure: String?
    private var generation = 0, compiles = 0
    private var finding: [String: Nudge] = [:]  // by size, those being built now
    private var ahead: [String] = []  // the sizes the page asks about next
    private var found: [String: [ChangedPart]?] = [:]  // what each changes in the model as it is, nil when no number close to it can be built
    private var foundIn: URL?  // where that is kept for the next time the model is the same, nil until looked for
    private var keepsFound = false  // something was found since
    private var nudges = 0
    private let changes: ReadyChanges?  // the example's, see readyChanges
    private var original: (code: [String: Date], same: Bool)?  // whether that code is the example's
    private var plain: (folder: URL, process: Process?)?  // a draft without the nudge, kept until the model changes
    private var sketchers: [Bool: Sketcher] = [:]  // the instant preview, see `sketch`; true: the live program
    private var sketcherTurn = 0
    private var live: LiveSource?  // what the live program was made from, nil until there is one
    private var ownLive = false  // it's the model's own, not the one that has every example
    private var liveFailed: LiveSource?  // code it can't be made from, not tried again
    private var liveCompiler: Process?
    private var picker: (turn: Int, process: Process, connection: NWConnection, output: Data)?  // a click on the model, see `pick`
    private var pickers = 0
    private var simulation: (id: String, folder: URL, process: Process)?  // the test under way, see `simulate`
    private var simulations = 0
    private var installer: (log: URL, process: Process, stopped: Bool)?  // of Gmsh and CalculiX, see `install`
    private var installFailure: String?
    private var libraryNames: SwiftColors.Names?  // for the code's colours, read on the first ask
    private var shapeSymbolCache: Completion.Symbols?  // for completion, read on the first ask

    private let project: Project
    private let code2cad: URL  // the package, to compile the runner
    private let asker: Asker  // a part described in words

    private let open: Bool  // the browser, once listening
    private var listener: NWListener?
    private let patience: Date  // the port was this process's own before: it is waited for until then, not given up
    private var opening: URL?  // the model to switch to, once the port is free
    private var closing = false  // for the start page, once the port is free
    private var openingTop: URL?  // where its folder tree starts, nil for its package
    private var given = ProcessInfo.processInfo.environment["CODE2CAD_TOP"].map { URL(fileURLWithPath: $0).standardizedFileURL }
    // the folder tree starts here: where c2c was opened, if this model is under it, else the package
    private var top: URL {
        given.flatMap { isInside(project.folder, $0) ? $0 : nil } ?? root
    }

    init(project: Project, code2cad: URL, ready: ReadyExamples.Example?, last: CompiledCode?, compiled hasProgram: Bool, open: Bool, port: UInt16, keeps: Bool) {
        self.open = open
        self.last = last
        self.hasProgram = hasProgram
        (self.ready, own) = (ready, ready == nil)
        changes = ready.flatMap { ReadyChanges(in: $0.changes) }
        viewer = code2cad.appendingPathComponent("Sources/Code2CAD/viewer")
        letCAD = letCADSources(code2cad)
        patience = keeps ? Date() + 10 : .distantPast
        self.project = project
        self.code2cad = code2cad
        root = project.root
        self.port = port
        previews = root.appendingPathComponent(".build/preview-\(project.module)-\(port)")  // one per viewer, as several can be open
        sources = project.sources
        asker = Asker(queue, preview: AskPreview(queue, in: previews, code2cad: code2cad))
    }

    // every uncommitted file under a folder, by full path, nil outside a git repository
    private func gitStatus(_ folder: URL) -> [String: String]? {
        func git(_ arguments: [String]) -> String? {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", folder.path] + arguments
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
        }
        guard let root = git(["rev-parse", "--show-toplevel"])?.trimmingCharacters(in: .whitespacesAndNewlines),
              let status = git(["status", "--porcelain=v1", "-z", "--untracked-files=all", "--", "."]) else { return nil }
        let rootPath = URL(fileURLWithPath: root).resolvingSymlinksInPath().path
        let folderPath = folder.resolvingSymlinksInPath().path
        var changes: [String: String] = [:]
        var entries = status.split(separator: "\0").makeIterator()
        while let entry = entries.next(), entry.count > 3 {
            let (code, path) = (entry.prefix(2), String(entry.dropFirst(3)))
            if code.contains("R") || code.contains("C") { _ = entries.next() }  // the old name follows
            let letter = code == "??" ? "U" : code.contains("D") ? "D" : code.contains("A") ? "A" : "M"
            // the same spelling of the path as the tree, which may go through a link
            changes[folder.path + (rootPath + "/" + path).dropFirst(folderPath.count)] = letter
        }
        return changes
    }

    // the model's files against the last commit, nil outside a git repository
    private func gitLines() -> [String: GitLines]? {
        func git(_ arguments: [String]) -> String? {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", sources.path] + arguments
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
        }
        guard let diff = git(["diff", "--no-color", "--no-ext-diff", "-U0", "--relative", "HEAD", "--", "."]) else { return nil }
        var lines: [String: GitLines] = [:]
        var file: String?
        var inHunk = false
        for line in diff.split(separator: "\n") {
            if line.hasPrefix("diff ") { (file, inHunk) = (nil, false); continue }
            if !inHunk, line.hasPrefix("+++ ") { file = line.hasPrefix("+++ b/") ? String(line.dropFirst(6)) : nil; continue }
            if inHunk, let file, line.hasPrefix("-") { lines[file]!.hunks[lines[file]!.hunks.count - 1].old.append(String(line.dropFirst())); continue }
            guard line.hasPrefix("@@ "), let file else { continue }
            inHunk = true
            // @@ -from,removed +start,count @@
            let parts = line.split(separator: " ")
            guard parts.count > 2 else { continue }
            func span(_ text: Substring) -> (Int, Int) {
                let n = text.dropFirst().split(separator: ",").map { Int($0) ?? 0 }
                return (n.first ?? 0, n.count > 1 ? n[1] : 1)
            }
            let ((_, removed), (start, count)) = (span(parts[1]), span(parts[2]))
            var found = lines[file, default: GitLines()]
            if count == 0 { found.deleted.append(start) }
            else if removed == 0 { found.added += Array(start..<start + count) }
            else { found.changed += Array(start..<start + count) }
            found.hunks.append(Hunk(at: count == 0 ? start : start - 1, count: count))
            lines[file] = found
        }
        for name in (git(["ls-files", "--others", "--exclude-standard", "--", "."]) ?? "").split(separator: "\n").map(String.init) {
            let text = (try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)) ?? ""
            lines[name] = GitLines(added: Array(1...max(1, text.split(separator: "\n", omittingEmptySubsequences: false).count)))
        }
        return lines
    }

    func run() throws -> Never {
        // stopped otherwise than by Ctrl+C in the terminal, which reaches them too, as by the app in the Dock: nothing goes on without it
        let stops = whenStopped(on: queue) { [self] number in
            for process in [compiler, liveCompiler, child, plain?.process, picker?.process, simulation?.process, installer?.process] + finding.values.map(\.process) where process?.isRunning == true { process?.terminate() }
            exit(128 + number)
        }
        try listen()
        withExtendedLifetime(stops) { dispatchMain() }
    }

    private func listen() throws {
        let options = NWParameters.tcp
        options.allowLocalEndpointReuse = true
        options.requiredLocalEndpoint = .hostPort(host: .init(WebAddress(port: port).interface), port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: options)
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: queue)
            receive(connection, Data())
        }
        listener.stateUpdateHandler = { [self] state in
            switch state {
            case .ready:
                print("Viewer: http://localhost:\(port)  (Ctrl+C to stop)")
                fflush(nil)
                openBrowser()
                code = codeDates()
                latest = SizeCode(texts())
                if let ready {
                    compiled = SizeCode(texts(of: ready.original))
                    live = previewBody(ready.original) == nil ? nil : try? liveSource(ready.original, for: project, code2cad: code2cad)
                    waiting = !latest.differsOnlyInSizes(from: compiled) && toldNumbers() == nil
                } else {
                    compiled = hasProgram ? last.map { SizeCode($0.texts) } ?? latest : SizeCode([:])
                    waiting = last != nil || !hasProgram
                    if hasProgram { keepProgram() }
                }
                showLast()
                refresh()
                if last != nil || !hasProgram { shownCurrent = false }
                if shown == nil || !shownCurrent || code.values.contains(where: { $0 > shown!.date }) {
                    shownCurrent = false
                    rebuild(values)
                }
                if ready == nil, last == nil, hasProgram { compileLive() } else { compile(ahead: !waiting) }  // so a change of the code finds everything but itself compiled
                watchCode()
                removeOthers()
            case .failed(.posix(.EADDRINUSE)) where Date() < patience, .waiting(.posix(.EADDRINUSE)) where Date() < patience:
                self.listener?.stateUpdateHandler = nil
                self.listener?.cancel()
                queue.asyncAfter(deadline: .now() + 0.2) { [self] in
                    do { try listen() } catch { print("FAILED: port \(port), \(error)"); exit(1) }
                }
            case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)):
                print("Already running: http://localhost:\(port)")
                openBrowser()
                exit(0)
            case .failed(let error): print("FAILED: port \(port), \(error)"); exit(1)
            case .cancelled: if let opening { switchTo(opening) } else if closing { toStartPage() }
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func openBrowser() {
        guard open else { return }
        Desktop.browse("http://localhost:\(port)")
    }

    // MARK: - builds

    // The model shown when this project was open last, by a viewer on any port, so that there is something to look at while
    // it's built again. When nothing changed since, it isn't built again
    private func showLast() {
        let files = FileManager.default
        let folder = previews.appendingPathComponent("last"), build = previews.deletingLastPathComponent()
        // the parts isolated then were only some of them
        var found: (folder: URL, report: Report, date: Date)?
        for (folder, date) in project.viewerBuilds() {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("report.json")), let report = try? JSONDecoder().decode(Report.self, from: data), report.focus == nil else { continue }
            found = (folder, report, date)
            break
        }
        if found == nil, !waiting, let ready, let report = report(in: ready.shapes) { found = (ready.shapes, report, .distantPast) }  // until it's built here, with its STEP files
        // what was built last on another computer
        let prebuilt = Prebuilt.folder(of: project)
        if found == nil, let report = report(in: prebuilt) { found = (prebuilt, report, modified(prebuilt.appendingPathComponent("report.json")) ?? .distantPast) }
        let kept = build.appendingPathComponent("last-\(project.module)-\(port)")
        try? files.removeItem(at: kept)
        if let found { try? files.copyItem(at: found.folder, to: kept) }  // another viewer may still show it
        try? files.removeItem(at: previews)
        guard let found, (try? files.createDirectory(at: previews, withIntermediateDirectories: true)) != nil, (try? files.moveItem(at: kept, to: folder)) != nil else { return }
        shown = ("/preview/last/", folder, found.date)
        // built whole, of the sizes in the code, after everything it's made from: the program and what the model reads, such as a STEP file
        shownCurrent = !found.report.draft && found.report.values.allSatisfy { $0.value == latest.defaults[$0.key] ?? $0.standard }
            && modified(Bundle.main.executableURL!) ?? .distantPast < found.date && !changed(since: found.date)
        if shownCurrent { shownSizes = latest.defaults }
    }

    // what viewers of this model on other ports left, once they're closed: the last of it was taken by showLast
    private func removeOthers() {
        let (project, port) = (project, port)
        DispatchQueue.global(qos: .utility).async {
            let here = project.folder.standardizedFileURL.path
            for other in project.viewerPorts() where other != port {
                switch portUse(other) {
                case .free: project.removeViewer(on: other)
                case .model(let model) where model != here: project.removeViewer(on: other)
                default: break  // open, or too busy to say
                }
            }
        }
    }

    // whether a file in the project's folder is newer, other than what is built or hidden
    private func changed(since date: Date) -> Bool {
        let found = FileManager.default.enumerator(at: project.folder, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles])
        while let file = found?.nextObject() as? URL {
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
            if values?.isDirectory == true {
                if builtFolders.contains(file.lastPathComponent) { found?.skipDescendants() }
            } else if let changed = values?.contentModificationDate, changed > date {
                return true
            }
        }
        return false
    }

    // picks up a finished `make build`
    private func refresh() {
        let folder = project.folder.appendingPathComponent("out")
        let file = folder.appendingPathComponent("report.json")
        guard let date = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date else { return }
        if shown == nil || date > shown!.date {
            shown = ("/out/", folder, date)
            (shownCurrent, shownSizes) = (true, nil)
            builtFocus = nil
            failure = nil
            values = [:]
            dropNudges()
        }
    }

    private func rebuild(_ values: [String: Double]) {
        self.values = values
        generation += 1
        checkAsked = false
        dropNudges()
        child?.terminate()
        child = nil
        failure = nil
        builtFocus = focus
        if !waiting { start(values, "draft", generation) }  // else it starts once the code is compiled
    }

    // MARK: - code

    private func codeDates() -> [String: Date] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)) ?? []
        var dates: [String: Date] = [:]
        for file in files where file.pathExtension == "swift" {
            dates[file.lastPathComponent] = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        }
        let config = Config.file(in: project.folder)  // also recompiled, it can change the sizes
        dates[config.lastPathComponent] = try? FileManager.default.attributesOfItem(atPath: config.path)[.modificationDate] as? Date
        return dates
    }

    // as texts() has the project's
    private func texts(of original: Project) -> [String: String] {
        var texts = original.texts()
        texts["code2cad.json"] = try? String(contentsOf: Config.file(in: original.folder), encoding: .utf8)
        return texts
    }

    private func texts() -> [String: String] {
        var texts: [String: String] = [:]
        for name in code.keys where name.hasSuffix(".swift") { texts[name] = try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8) }
        texts["code2cad.json"] = try? String(contentsOf: Config.file(in: project.folder), encoding: .utf8)
        return texts
    }

    private func watchCode() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.25)
        timer.setEventHandler { [self] in
            draftBuilt()
            let now = codeDates()
            guard now != code else { return }
            code = now
            codeChanged()
        }
        timer.resume()
        self.timer = timer
    }

    private func codeChanged() {
        let before = latest
        latest = SizeCode(texts())
        guard latest != before else { return }
        if latest.differsOnlyInColors(from: before) { return }  // the page picks them up with the state
        for key in latest.changes(from: before).keys { values[key] = nil }  // the code was changed last, so it wins over the slider
        values = values.filter { latest.defaults[$0.key] != nil }  // a size that is gone, or whose struct has another name
        // the sizes a slider was let go at, written into the code a moment later: the model has them already, or is being built with them
        let sizes = latest.defaults.merging(values) { $1 }
        if codeError == nil, !waiting, latest.differsOnlyInSizes(from: before), focus == builtFocus,
           child != nil ? building && builtSizes == sizes : stage == nil && failure == nil && shownCurrent && shownSizes == sizes {
            shownCurrent = shownCurrent && shownSizes == sizes
            foundIn = nil
            return compile()
        }
        generation += 1
        shownCurrent = false
        dropNudges()
        child?.terminate()
        child = nil
        stage = nil
        codeError = nil
        // new sizes are given to the program we have, other numbers to the live one, and compiled meanwhile
        waiting = !latest.differsOnlyInSizes(from: compiled) && toldNumbers() == nil
        compile()
        if !waiting { rebuild(values) }
    }

    // the page can only swap numbers for numbers, true for false or colours for colours, and only if the files still have the old ones there. All of them or none
    private func change(_ edits: [NumberEdit]) -> Bool {
        var before: [String: String] = [:]
        var after: [String: [String]] = [:]
        for edit in edits {
            let color = edit.old.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil && edit.new.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil
            guard code[edit.file] != nil, edit.swapsValues || color else { return false }
            if after[edit.file] == nil {
                guard let text = try? String(contentsOf: sources.appendingPathComponent(edit.file), encoding: .utf8) else { return false }
                before[edit.file] = text
                after[edit.file] = text.components(separatedBy: "\n")
            }
            guard let lines = after[edit.file], lines.indices.contains(edit.line) else { return false }
            let line = lines[edit.line] as NSString
            let range = NSRange(location: edit.column, length: edit.old.utf16.count)
            guard edit.column >= 0, edit.column <= line.length - range.length, line.substring(with: range) == edit.old else { return false }
            after[edit.file]![edit.line] = line.replacingCharacters(in: range, with: edit.new)
        }
        var done = true
        for (name, lines) in after where done { done = write(lines.joined(separator: "\n"), to: name) }
        if !done { for (name, text) in before { _ = write(text, to: name) } }
        code = codeDates()
        codeChanged()
        return done
    }

    // puts lines back as git had them, or undoes that
    private func change(_ edit: LinesEdit) -> Bool {
        guard code[edit.file] != nil, let text = try? String(contentsOf: sources.appendingPathComponent(edit.file), encoding: .utf8) else { return false }
        var lines = text.components(separatedBy: "\n")
        guard edit.at >= 0, edit.at + edit.remove.count <= lines.count, Array(lines[edit.at..<edit.at + edit.remove.count]) == edit.remove else { return false }
        lines.replaceSubrange(edit.at..<edit.at + edit.remove.count, with: edit.insert)
        guard write(lines.joined(separator: "\n"), to: edit.file) else { return false }
        code = codeDates()
        codeChanged()
        return true
    }

    private func write(_ text: String, to name: String) -> Bool {
        (try? text.write(to: sources.appendingPathComponent(name), atomically: true, encoding: .utf8)) != nil
    }

    // what the loader shows: compiling, then the builder's steps as its log tells them
    private func steps() -> [Step]? {
        guard let stage else { return nil }
        let draft = stage != "exact" && stage != "check"
        var list: [Step] = []
        if stage == "code" {
            var step = Step(key: "compile", label: "Compiling Swift", state: "active")
            if let compileLog, let text = try? String(contentsOf: compileLog, encoding: .utf8), let count = text.matches(of: /\[(\d+)\/(\d+)\]/).last {
                (step.done, step.total) = (Int(count.1) ?? 0, Int(count.2) ?? 0)
            }
            (step.elapsed, step.expected) = (Date().timeIntervalSince(compileStarted), compileSeconds)
            list.append(step)
        }
        var at: (key: String, done: Int, total: Int, since: Double)?
        if stage != "code", let buildLog, let text = try? String(contentsOf: buildLog, encoding: .utf8),
           let line = text.split(separator: "\n").last(where: { $0.hasPrefix("PROGRESS\t") }) {
            let f = line.split(separator: "\t").map(String.init)
            if f.count == 5 { at = (f[1], Int(f[2]) ?? 0, Int(f[3]) ?? 0, Double(f[4]) ?? 0) }
        }
        let names = [("shapes", "Building shapes in OpenCascade"), ("mesh", "Meshing parts"), ("references", "Meshing reference parts")]
            + (draft ? [] : [("3mf", "Writing the 3MF files"), ("assembly", "Writing the assembly STEP"), ("checks", "Checking for clashes")]) + (draft || !latest.checksRequirements ? [] : [("requirements", "Checking requirements")])
        let current = stage == "code" ? -1 : names.firstIndex { $0.0 == at?.key } ?? 0
        for (i, (key, label)) in names.enumerated() {
            var step = Step(key: key, label: label, expected: timings[draft ? "draft" : stage]?[key])
            if i < current { step.state = "done" }
            if i == current {
                step.state = "active"
                (step.done, step.total) = (at?.done ?? 0, at?.total ?? 0)
                step.elapsed = at.map { Date().timeIntervalSince1970 - $0.since }
            }
            list.append(step)
        }
        return list
    }

    // this server keeps running, the next build uses the new program
    // ahead: of any change, so behind whatever else runs, and nobody has to know when it fails: the change compiles again
    private func compile(ahead: Bool = false) {
        compiler?.terminate()
        stopLiveCompiler()  // the package compiles one thing at a time
        compiles += 1
        let process = Process()
        let output = root.appendingPathComponent(".build/compile-\(project.module)-\(compiles).txt")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        let log = try? FileHandle(forWritingTo: output)
        let source = latest, code = CompiledCode(project)
        do {
            let problems = try writeHarness(project, code2cad: code2cad)
            if let first = problems.first { throw ConfigError(first) }
        } catch {
            if ahead { return }
            codeError = "\(error)"
            waiting = false
            return
        }
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = StudioLibrary(code2cad).compiling(project.runnerName, of: project)
        if !waiting { process.qualityOfService = .utility }  // the model is being built meanwhile, and that is waited for
        process.standardOutput = log
        process.standardError = log
        process.terminationHandler = { [self] process in
            queue.async { self.finishedCompiling(process, source, code, output, ahead: ahead) }
        }
        do {
            try process.run()
            compiler = process
            (compileLog, compileStarted) = (output, Date())
            if waiting { stage = "code" }
        } catch {
            compiler = nil
            if !ahead { codeError = "\(error)" }
        }
    }

    private func finishedCompiling(_ process: Process, _ source: SizeCode, _ code: CompiledCode?, _ output: URL, ahead: Bool) {
        let text = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: output)
        guard process === compiler else { return }
        compiler = nil
        compileLog = nil
        if process.terminationStatus == 0 { compileSeconds = Date().timeIntervalSince(compileStarted) }
        if waiting { stage = nil }
        defer { compileLive() }
        guard process.terminationStatus == 0 else {
            if ahead, !waiting { return }
            codeError = firstError(text)
            waiting = false  // sizes can still be changed, with the last good program
            return
        }
        compiled = source
        own = true
        code?.keep(for: project, code2cad: code2cad)
        keepProgram()
        guard waiting else { return }
        waiting = false
        rebuild(values)
    }

    // The live program, for the preview of numbers typed in the code and builds with them, see LiveCode: after the model's
    // own, and behind whatever else runs. One made earlier still answers when only numbers changed since
    private func compileLive() {
        guard codeError == nil, compiler == nil, liveCompiler == nil, previewBody(project) != nil,
              let wanted = try? liveSource(project, code2cad: code2cad), live?.covers(wanted) != true, liveFailed?.covers(wanted) != true,
              let source = try? writeLive(project, code2cad: code2cad) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = StudioLibrary(code2cad).compiling(project.liveName, of: project)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility
        process.terminationHandler = { [self] process in
            queue.async { self.finishedLive(process, source) }
        }
        guard (try? process.run()) != nil else { return }
        liveCompiler = process
    }

    private func finishedLive(_ process: Process, _ source: LiveSource) {
        guard process === liveCompiler else { return }
        liveCompiler = nil
        guard process.terminationStatus == 0 else {
            liveFailed = source  // numbers typed in this code wait for the build, as other changes do
            return
        }
        stopSketcher(true)
        try? FileManager.default.removeItem(at: liveProgram)
        guard (try? FileManager.default.copyItem(at: project.live, to: liveProgram)) != nil else { return live = nil }
        live = source
        ownLive = true
        startSketcher(true)  // the first number typed doesn't wait for it to start
    }

    // The numbers that make the live program build the code as it is now, by their place in it: a constant that is another
    // is seen without waiting for the compile. nil when the model's own program does it, or only a compile can
    private func toldNumbers() -> [String: String]? {
        guard !latest.differsOnlyInSizes(from: compiled), let live, let now = try? liveSource(project, code2cad: code2cad) else { return nil }
        return live.numbers(toBuild: now).map { Dictionary(uniqueKeysWithValues: $0.map { ("\($0)", $1) }) }
    }

    // a build with the live program found a number it can't be told, so it waits for the compile after all
    private func waitForCompile() -> Bool {
        if compiler != nil {
            waiting = true
            stage = "code"
        } else if latest.differsOnlyInSizes(from: compiled) {  // done meanwhile
            rebuild(values)
        } else {
            return false
        }
        return true
    }

    private func stopLiveCompiler() {
        let old = liveCompiler
        liveCompiler = nil
        old?.terminate()
    }

    private var liveProgram: URL { project.live.deletingLastPathComponent().appendingPathComponent("\(project.liveName)-\(port)") }

    // builds use a copy, the compiler may be replacing the original
    private var program: URL { project.runner.deletingLastPathComponent().appendingPathComponent("\(project.runnerName)-builder-\(port)") }

    // told the program that builds, previews and picks, and what for: the model's own, or the one that has every example
    private func setProgram(of process: Process, live: Bool = false, _ arguments: [String]) {
        if let ready, !(live ? ownLive : own) {
            process.executableURL = ready.program
            process.arguments = ready.arguments(for: project, code2cad: code2cad, live: live) + arguments
        } else {
            process.executableURL = live ? liveProgram : program
            process.arguments = arguments
        }
    }

    private func keepProgram() {
        stopSketcher(false)  // the next preview asks the new program
        try? FileManager.default.removeItem(at: program)
        try? FileManager.default.copyItem(at: project.runner, to: program)
    }

    // "error: /path/Cap.swift:8:24 message" or "/path/Cap.swift:8:24: error: message" becomes "Cap.swift, line 8: message"
    private func firstError(_ text: String) -> String {
        let text = text.replacing(/\u{1B}\[[0-9;]*m/, with: "").replacing(/\u{1B}\]8;;[^\u{1B}]*\u{1B}\\/, with: "")  // colours and links
        let errors = text.split(separator: "\n").filter { $0.contains("error: ") }
        for line in errors {
            guard let found = line.firstMatch(of: /(\w+\.swift):(\d+):\d+:? (?:error: )?(.+)/) else { continue }
            return "\(found.1), line \(found.2): \(String(found.3).components(separatedBy: ": FixIt(")[0])"
        }
        return errors.first.map { String($0.prefix(300)) } ?? "The code could not be compiled"
    }

    // numbers: told to the live program, nil for the model's own
    private func arguments(_ values: [String: Double], _ folder: URL, draft: Bool, quick: Bool = false, only: Set<String>?, numbers: [String: String]?) throws -> [String] {
        let params = folder.appendingPathComponent("params.json")
        try JSONEncoder().encode(values).write(to: params)
        let defaults = folder.appendingPathComponent("defaults.json")
        try JSONEncoder().encode(latest.changes(from: compiled)).write(to: defaults)
        var focused: [String] = []
        if let only {
            let file = folder.appendingPathComponent("only.json")
            try JSONEncoder().encode(only.sorted()).write(to: file)
            focused = ["--only", file.path]
        }
        var told: [String] = []
        if let numbers {
            let file = folder.appendingPathComponent("numbers.json")
            try JSONEncoder().encode(numbers).write(to: file)
            told = ["--numbers", file.path]
        }
        return ["build", folder.path, "--params", params.path, "--defaults", defaults.path] + focused + told + (draft ? ["--draft"] : []) + (quick ? ["--quick"] : [])
    }

    // step: draft, exact or check. A draft's program goes on to the exact model, with the shapes it has
    private func start(_ values: [String: Double], _ step: String, _ turn: Int) {
        let name = "\(turn)-\(step)"
        let folder = previews.appendingPathComponent(name)
        let exact = step == "draft" ? previews.appendingPathComponent("\(turn)-exact") : nil
        let process = Process()
        let output = folder.appendingPathComponent("log.txt")
        let numbers = toldNumbers(), made = numbers == nil ? nil : live?.code
        do {
            exact.map { try? FileManager.default.removeItem(at: $0) }  // one there says that the draft is done
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: output.path, contents: nil)
            let log = try FileHandle(forWritingTo: output)
            process.currentDirectoryURL = project.folder
            setProgram(of: process, live: numbers != nil, try arguments(values, folder, draft: step == "draft", quick: step == "exact", only: builtFocus, numbers: numbers) + (exact.map { exact in
                // the parts that are the same in the model shown don't have to be built for the draft
                ["--then", exact.path] + (shown.map { ["--beside", $0.folder.path] } ?? [])
            } ?? []))
            process.standardOutput = log
            process.standardError = log
            process.terminationHandler = { [self] _ in
                queue.async { self.finished(values, step, turn, name, folder, output, made) }
            }
            try process.run()
            child = process
            draft = exact.map { (turn, name, folder, $0, made) }
            building = codeError == nil  // else it's the last good program, of older code
            builtSizes = latest.defaults.merging(values) { $1 }
            (buildFolder, buildLog) = (folder, output)
            stage = step
        } catch {
            stage = nil
            failure = "\(error)"
        }
    }

    // the draft is shown as soon as its program is at the exact model, which it makes that model's folder for
    private func draftBuilt() {
        guard let draft, draft.turn == generation, FileManager.default.fileExists(atPath: draft.exact.path), let report = report(in: draft.folder) else { return }
        self.draft = nil
        show(draft.name, draft.folder, draft.made)
        timings["draft"] = report.steps
        if focus == builtFocus, plain == nil { plain = (draft.folder, nil) }
        buildFolder = draft.exact
        stage = "exact"
    }

    // its program says nothing when the draft is done, so it is looked for often while the page waits
    private func watchDraft() {
        guard !isWatchingDraft, draft != nil, news.isWaitedFor else { return }
        isWatchingDraft = true
        queue.asyncAfter(deadline: .now() + 0.02) { [self] in
            isWatchingDraft = false
            draftBuilt()
            watchDraft()
        }
    }

    // made: the code of the live program, when that built it
    private func finished(_ values: [String: Double], _ step: String, _ turn: Int, _ name: String, _ folder: URL, _ log: URL, _ made: LiveCode?) {
        let exact = previews.appendingPathComponent("\(turn)-exact")
        guard turn == generation else {
            try? FileManager.default.removeItem(at: folder)
            if step == "draft" { try? FileManager.default.removeItem(at: exact) }
            return
        }
        draftBuilt()
        let (name, folder, step) = step == "draft" && stage == "exact" ? (exact.lastPathComponent, exact, "exact") : (name, folder, step)
        child = nil
        stage = nil
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        let said = text.split(separator: "\n").last { $0.hasPrefix("FAILED: ") }.map { String($0.dropFirst(8)) }
        guard let report = report(in: folder) else {
            if made != nil, said == "\(BuildError(cantBeTold))", waitForCompile() { return }
            failure = said ?? "The build crashed"
            return
        }
        show(name, folder, made)
        timings[step] = report.steps
        if step == "draft" { start(values, "exact", turn) } else if checkAsked { check() }
    }

    private func report(in folder: URL) -> Report? {
        try? JSONDecoder().decode(Report.self, from: Data(contentsOf: folder.appendingPathComponent("report.json")))
    }

    private func show(_ name: String, _ folder: URL, _ made: LiveCode?) {
        if let made { placeCalls(folder, made) }
        let old = shown?.folder
        shown = ("/preview/\(name)/", folder, Date())
        (shownCurrent, shownSizes) = (building, builtSizes)
        if let old, old != folder, old != plain?.folder, old.path.hasPrefix(previews.path) { removeLater(old) }
    }

    // The exact check of the model shown, which can take minutes: builds only look for clashes and measure the requirements on the meshes.
    // Asked while it's being built, it comes after that
    private func check() {
        checkAsked = stage != nil && stage != "check"
        guard stage == nil, builtFocus == nil else { return }
        start(values, "check", generation)
    }

    // The live program's code is longer on the lines with numbers, and may be spaced otherwise, so where it says a part's
    // colour and material are written isn't where they are in the files
    private func placeCalls(_ folder: URL, _ made: LiveCode) {
        guard var report = try? JSONDecoder().decode(Report.self, from: Data(contentsOf: folder.appendingPathComponent("report.json"))) else { return }
        let now = LiveCode(texts())
        func place(_ file: String?, _ line: Int?, _ column: Int?) -> (line: Int, column: Int)? {
            guard let file, let line, let column else { return nil }
            return made.place(file, line: line, column: column, in: now)
        }
        func placed(_ part: Report.Part) -> Report.Part {
            var part = part
            if var paint = part.paint, let at = place(paint.file, paint.line, paint.column) {
                (paint.line, paint.column) = (at.line, at.column)
                part.paint = paint
            }
            if var material = part.material, let at = place(material.file, material.line, material.column) {
                (material.line, material.column) = (at.line, at.column)
                part.material = material
            }
            return part
        }
        report.parts = report.parts.map(placed)
        report.references = report.references.map(placed)
        try? report.write(to: folder)
    }

    // MARK: - what a size changes

    // next: the sizes that are asked about after this one, found meanwhile
    private func startNudge(_ key: String, next: [String], _ connection: NWConnection) {
        switch readyChanges()?.answer(key) {
        case .parts(let parts): return answer(parts, [connection])
        case .some(.none): return answer(nil, [connection])
        case .unknown, nil: break
        }
        guard stage != "draft", stage != "code", let shown,
              let report = try? JSONDecoder().decode(Report.self, from: Data(contentsOf: shown.folder.appendingPathComponent("report.json"))) else {
            return send(connection, 409, "text/plain", Data("not now".utf8))
        }
        recallFound()
        if !next.isEmpty { ahead = next }
        if let known = found[key] {
            answer(known, [connection])
        } else if finding[key] != nil {
            finding[key]?.waiting.append(connection)
        } else {
            let tries = tries(key, report)
            guard !tries.isEmpty || !key.contains(":") || liveCompiler == nil || live?.code.changes(to: LiveCode(texts()), fresh: true) != nil else { return send(connection, 409, "text/plain", Data("not now".utf8)) }
            // room for it: one that nobody asked for yet, else the one asked for first
            if finding.count >= Self.mostNudges, let other = finding.min(by: { ($0.value.waiting.count, $0.value.turn) < ($1.value.waiting.count, $1.value.turn) })?.key { stopNudge(other) }
            find(key, tries, [connection])
        }
        findAhead(report)
    }

    // a draft uses little more than one core
    private static var mostNudges: Int { max(1, min(6, ProcessInfo.processInfo.activeProcessorCount * 3 / 4)) }

    private func findAhead(_ report: Report) {
        while finding.count < Self.mostNudges, !ahead.isEmpty {
            let key = ahead.removeFirst()
            guard found[key] == nil, finding[key] == nil, case let tries = tries(key, report), !tries.isEmpty else { continue }
            find(key, tries, [])
        }
    }

    private func find(_ key: String, _ tries: [Nudged], _ waiting: [NWConnection]) {
        nudges += 1
        finding[key] = Nudge(turn: nudges, waiting: waiting, folder: previews.appendingPathComponent("nudge-\(nudges)"), tries: tries)
        if plain == nil {
            let folder = previews.appendingPathComponent("plain-\(nudges)")
            plain = (folder, nil)
            plain?.process = sample(Nudged(values: values), folder) { [self] done in
                guard plain?.folder == folder else { return }
                plain?.process = nil
                if done { for key in Array(finding.keys) { answerNudge(key) } } else { dropNudges(422) }
            }
        }
        tryNudge(key)
    }

    private func tries(_ key: String, _ report: Report) -> [Nudged] { Nudged.tries(key, report, values: values, texts: texts(), live: live) }

    // what was found when the example was made ready, while it is as it was then
    private func readyChanges() -> ReadyChanges? {
        guard let changes, let ready, focus == nil, let shown, shown.base != "/out/", values.allSatisfy({ latest.defaults[$0.key] == $0.value }) else { return nil }
        if original?.code != code { original = (code, texts() == texts(of: ready.original)) }
        return original?.same == true ? changes : nil
    }

    private func tryNudge(_ key: String) {
        guard let nudge = finding[key] else { return }
        guard let next = nudge.tries.first else { return foundNudge(key, nil) }
        finding[key]?.tries.removeFirst()
        finding[key]?.by = next.by
        finding[key]?.process = sample(next, nudge.folder, beside: plain.flatMap { $0.process == nil ? $0.folder : nil }, waited: !nudge.waiting.isEmpty) { [self] done in
            guard finding[key]?.turn == nudge.turn else { return }
            finding[key]?.process = nil
            finding[key]?.ready = done
            done ? answerNudge(key) : tryNudge(key)
        }
    }

    private func sample(_ asked: Nudged, _ folder: URL, beside: URL? = nil, waited: Bool = true, _ done: @escaping @Sendable (Bool) -> Void) -> Process? {
        let process = Process()
        let numbers = asked.numbers ?? toldNumbers()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            process.currentDirectoryURL = project.folder
            setProgram(of: process, live: numbers != nil, try arguments(asked.values, folder, draft: true, only: focus, numbers: numbers)  // only what is isolated can show a change
                + (beside.map { ["--beside", $0.path] } ?? []))
            if !waited { process.qualityOfService = .utility }
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { [self] _ in
                queue.async { done(FileManager.default.fileExists(atPath: folder.appendingPathComponent("report.json").path)) }
            }
            try process.run()
            return process
        } catch {
            queue.async { done(false) }
            return nil
        }
    }

    // the surfaces the nudge moved, found in Code2CADCore and written as STL files beside the drafts for the page to load
    private func answerNudge(_ key: String) {
        guard let nudge = finding[key], nudge.ready, let plain, plain.process == nil else { return }
        finding[key]?.ready = false
        let before = plain.folder
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let parts = ChangedPart.find(before, nudge.folder, by: nudge.by)
            queue.async { [self] in
                guard finding[key]?.turn == nudge.turn else { return }
                foundNudge(key, parts)
            }
        }
    }

    // nil: no number close to it can be built
    private func foundNudge(_ key: String, _ parts: [ChangedPart]?) {
        guard let nudge = finding.removeValue(forKey: key) else { return }
        found.updateValue(parts, forKey: key)
        keepsFound = true
        answer(parts, nudge.waiting)
        removeLater(nudge.folder)
        if let report = shownReport() { findAhead(report) }
        if finding.isEmpty || found.count % 8 == 0 { keepFound() }
    }

    private func answer(_ parts: [ChangedPart]?, _ connections: [NWConnection]) {
        guard !connections.isEmpty else { return }
        guard let parts else { return connections.forEach { send($0, 422, "text/plain", Data("no number close to it can be built".utf8)) } }
        let previews = previews
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let answer = (try? JSONEncoder().encode(Self.answer(parts, into: previews))) ?? Data()
            queue.async { [self] in connections.forEach { send($0, 200, "application/json", answer) } }
        }
    }

    // What was found is kept beside the builds, for when the model is the same again: opened another time, or a number put back.
    // Its folder is named after all that the model is made from
    private struct MadeFrom: Encodable { let texts: [String: String], values: [String: Double], files: [String: Date], studio: String }
    private func foundFolder() -> URL {
        var files: [String: Date] = [:]  // that the model may read, such as a STEP file
        let all = FileManager.default.enumerator(at: project.folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles])
        while let file = all?.nextObject() as? URL {
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            if builtFolders.contains(file.lastPathComponent) { all?.skipDescendants() }
            if values?.isRegularFile == true, file.pathExtension != "swift", !["code2cad.json", "simulation.json"].contains(file.lastPathComponent) { files[file.path] = values?.contentModificationDate }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let made = MadeFrom(texts: texts(), values: values.filter { latest.defaults[$0.key] != $0.value }, files: files, studio: StudioLibrary(code2cad).version)
        let name = FileEdit.fingerprint((try? encoder.encode(made)) ?? Data()).prefix(24)
        return root.appendingPathComponent(".build/changes-\(project.module)/\(name)")
    }

    private func recallFound() {
        guard foundIn == nil, focus == nil else { return }
        let folder = foundFolder()
        foundIn = folder
        guard let kept = ReadyChanges(in: folder) else { return }
        for key in kept.keys where found[key] == nil {
            switch kept.answer(key) {
            case .parts(let parts): found[key] = parts
            case .none: found.updateValue(nil, forKey: key)
            case .unknown: break
            }
        }
    }

    private func keepFound() {
        guard keepsFound, let folder = foundIn else { return }
        keepsFound = false
        let found = found
        DispatchQueue.global(qos: .utility).async {
            let files = FileManager.default, all = folder.deletingLastPathComponent()
            let part = all.appendingPathComponent("\(folder.lastPathComponent)-\(UUID().uuidString.prefix(8))")
            guard (try? ReadyChanges.write(found, to: part)) != nil else { return _ = try? files.removeItem(at: part) }
            try? files.removeItem(at: folder)
            try? files.moveItem(at: part, to: folder)
            // the latest ones, up to 50 MB for a project
            let kept = ((try? files.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? []).map { ($0, modified($0) ?? .distantPast) }.sorted { $0.1 > $1.1 }
            var room = 50_000_000
            for (n, (old, _)) in kept.enumerated() {
                let meshes = (try? files.contentsOfDirectory(at: old, includingPropertiesForKeys: [.fileSizeKey])) ?? []
                room -= meshes.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
                if n > 0, room < 0 { try? files.removeItem(at: old) }
            }
        }
    }

    private struct NudgeAnswer: Encodable {
        // rates: mm each triangle of the file goes outwards when the size is one more
        struct Part: Encodable { let name: String; let moves: Bool; let file: String; let rates: [Double?] }
        let parts: [Part]
    }

    private static func answer(_ found: [ChangedPart], into previews: URL) -> NudgeAnswer {
        let folder = previews.appendingPathComponent("changes-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let written = found.enumerated().compactMap { n, change -> NudgeAnswer.Part? in
            let name = "change-\(n).stl"
            guard (try? STL.write(change.positions).write(to: folder.appendingPathComponent(name))) != nil else { return nil }
            return .init(name: change.name, moves: change.moves, file: "/preview/\(folder.lastPathComponent)/\(name)", rates: change.rates)
        }
        return NudgeAnswer(parts: written)
    }

    // MARK: - what the page shows, from Code2CADCore

    private struct ViewState: Encodable {
        struct Requirements: Encodable { let summary: String; let details: [String: String] }
        let reads: [String: [String]]  // layer: the sizes its code reads
        let colors: ColorAssignment
        let places: [String: SizePlace]  // where each size's number is in the code
        let requirements: Requirements
    }

    private func shownReport() -> Report? {
        guard let shown, var report = report(in: shown.folder) else { return nil }
        if shownCurrent {  // built with a slider's sizes, which the code has by now
            for i in report.values.indices { report.values[i].standard = latest.defaults[report.values[i].key] ?? report.values[i].standard }
        }
        return report
    }

    private func viewState() -> ViewState {
        let report = shownReport()
        var texts: [String: String] = [:]
        for name in code.keys where name.hasSuffix(".swift") { texts[name] = try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8) }
        let sizes = (report?.values ?? []).map { (key: $0.key, owner: $0.owner, field: $0.field) }
        let layers = (report?.layers ?? []).map { (label: $0.label, file: $0.file, find: $0.find) }
        let parts = ((report?.parts ?? []) + (report?.references ?? [])).map { (name: $0.name, json: $0.color, layer: $0.layer) }
        let paints = Dictionary(((report?.parts ?? []) + (report?.references ?? [])).compactMap { part in part.paint.map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a })
        let hunks = (gitLines() ?? [:]).mapValues { $0.hunks.map { GitHunk(at: $0.at, count: $0.count, old: $0.old) } }
        let requirements = report?.requirements ?? []
        var details: [String: String] = [:]
        for r in requirements {
            let spots = r.spots.map { RequirementText.Spot(part: $0.part, other: $0.other, value: $0.value) }
            details[r.key] = RequirementText.detail(status: r.status, check: r.check, measured: r.measured, note: r.note, spots: spots)
        }
        return ViewState(reads: RelatedSizes.byLayer(texts: texts, layers: layers, sizes: sizes),
                         colors: ColorAssignment(marks: latest.colors, parts: parts, layers: layers, sizes: sizes.map { ($0.key, $0.owner) }, paints: paints),
                         places: SizePlaces.find(texts: texts, sizes: sizes, hunks: hunks),
                         requirements: .init(summary: RequirementText.summary(requirements.map { ($0.status, $0.check) }), details: details))
    }

    // the Swift files of a folder of the LetCAD package
    private func swiftTexts(_ folder: URL) -> [String] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
        return names.compactMap { try? String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }
    }

    private func partsLibrary() -> [(file: String, text: String)] {
        let folder = letCAD.deletingLastPathComponent().appendingPathComponent("Parts")
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
        return names.compactMap { name in (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)).map { (name, $0) } }
    }

    // the names that colour a file's code: LetCAD's, its parts library's, and the model's other files'
    private func colorNames(besides file: String) -> SwiftColors.Names {
        let others = code.keys.filter { $0 != file && $0.hasSuffix(".swift") }.compactMap { try? String(contentsOf: sources.appendingPathComponent($0), encoding: .utf8) }
        return libraryColorNames().adding(SwiftColors.model(others))
    }

    private func libraryColorNames() -> SwiftColors.Names {
        let library = libraryNames ?? SwiftColors.library(swiftTexts(letCAD) + swiftTexts(letCAD.deletingLastPathComponent().appendingPathComponent("Parts")))
        libraryNames = library
        return library
    }

    // the LetCAD library's names, read once from its sources
    private func shapeSymbols() -> Completion.Symbols {
        if let known = shapeSymbolCache { return known }
        let symbols = Completion.symbols(swiftTexts(letCAD))
        shapeSymbolCache = symbols
        return symbols
    }

    private func stopNudge(_ key: String, _ status: Int = 409) {
        guard let old = finding.removeValue(forKey: key) else { return }
        old.process?.terminate()
        for connection in old.waiting { send(connection, status, "text/plain", Data("stopped".utf8)) }
        removeLater(old.folder)
    }

    private func dropNudges(_ status: Int = 409) {
        keepFound()
        for key in Array(finding.keys) { stopNudge(key, status) }
        (ahead, found, foundIn) = ([], [:], nil)
        plain?.process?.terminate()
        if let folder = plain?.folder, folder != shown?.folder { removeLater(folder) }
        plain = nil
    }

    // pages may still be loading it
    private func removeLater(_ folder: URL) {
        queue.asyncAfter(deadline: .now() + 20) { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: - instant preview

    // The program runs once and stays, describing the model for each set of sizes it is given, without
    // OpenCascade making anything: the viewer draws that on the GPU while the draft is built.
    private struct Sketcher {
        let turn: Int  // which one, so a late answer from one that was stopped is dropped
        let process: Process
        let input: FileHandle
        var waiting: [(connection: NWConnection, asked: Date, code: String)] = []  // answered in order
        var output = Data()  // what has come back after the last whole line
    }

    // What an answer shows of the code: "built", what the model on screen was made of; "saved", newer than that;
    // "typed", with numbers that aren't saved yet; "older", without the changes since, which need a compile
    private struct SketchPlan {
        var live = false
        var request: SketchRequest
        var code: String
    }

    // drafts: the files typed in and not saved
    private func plan(_ values: [String: Double], _ drafts: [String: String]) -> SketchPlan {
        let only = focus?.sorted()
        let saved = texts()
        let typed = saved.merging(drafts.filter { saved[$0.key] != nil }) { $1 }
        // the program the model is built with, when the code differs from its own only in sizes; else the live one
        func ask(_ texts: [String: String], _ code: String) -> SketchPlan? {
            let sizes = SizeCode(texts)
            // a size typed was changed last, so it wins over its slider
            let values = values.filter { key, _ in sizes.defaults[key] == latest.defaults[key] }
            if sizes.differsOnlyInSizes(from: compiled) {
                return SketchPlan(request: SketchRequest(values: values, defaults: sizes.changes(from: compiled), only: only), code: code)
            }
            guard let live, let numbers = live.code.changes(to: LiveCode(texts)) else { return nil }
            return SketchPlan(live: true, request: SketchRequest(values: values, defaults: [:], only: only, numbers: Dictionary(uniqueKeysWithValues: numbers.map { ("\($0)", $1) })), code: code)
        }
        let asSaved = shownCurrent ? "built" : "saved"
        let changed = drafts.isEmpty ? [:] : LiveCode(saved).changes(to: LiveCode(typed))
        if let found = ask(typed, changed?.isEmpty == true ? asSaved : "typed") { return found }
        return ask(saved, drafts.isEmpty || changed?.isEmpty == true ? asSaved : "older")
            ?? SketchPlan(request: SketchRequest(values: values, defaults: latest.changes(from: compiled), only: only), code: "older")
    }

    private func sketch(_ asked: SketchBody, _ connection: NWConnection) {
        let plan = plan(asked.values, asked.drafts ?? [:])
        let live = plan.live
        if let oldest = sketchers[live]?.waiting.first, Date().timeIntervalSince(oldest.asked) > 3 { stopSketcher(live) }  // stuck in the model's code
        guard (sketchers[live]?.waiting.count ?? 0) < 4 else { return send(connection, 429, "text/plain", Data("busy".utf8)) }
        if sketchers[live] == nil { startSketcher(live) }
        guard sketchers[live] != nil else { return send(connection, 503, "text/plain", Data("no preview".utf8)) }
        guard var line = try? JSONEncoder().encode(plan.request) else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
        line.append(0x0a)
        sketchers[live]?.waiting.append((connection, Date(), plan.code))
        do {
            try sketchers[live]?.input.write(contentsOf: line)
        } catch {
            stopSketcher(live)
        }
    }

    private func startSketcher(_ live: Bool) {
        signal(SIGPIPE, SIG_IGN)  // a write to one that quit fails instead of stopping the server
        sketcherTurn += 1
        let turn = sketcherTurn
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.currentDirectoryURL = project.folder
        setProgram(of: process, live: live, ["sketch"])
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            queue.async { self.sketched(data, live, turn) }
        }
        process.terminationHandler = { [self] _ in
            queue.async { if self.sketchers[live]?.turn == turn { self.stopSketcher(live) } }
        }
        do {
            try process.run()
            sketchers[live] = Sketcher(turn: turn, process: process, input: input.fileHandleForWriting)
        } catch {
            sketchers[live] = nil
        }
    }

    private func sketched(_ data: Data, _ live: Bool, _ turn: Int) {
        guard sketchers[live]?.turn == turn, !data.isEmpty else { return }
        sketchers[live]?.output.append(data)
        while let output = sketchers[live]?.output, let end = output.firstIndex(of: 0x0a) {
            let line = output[output.startIndex..<end]
            sketchers[live]?.output = Data(output[(end + 1)...])
            let mark = Data("SKETCH\t".utf8)
            guard line.starts(with: mark), let first = sketchers[live]?.waiting.first else { continue }  // something the model printed
            sketchers[live]?.waiting.removeFirst()
            send(first.connection, 200, "application/json", Self.withShaders(Data(line.dropFirst(mark.count)), code: first.code))
        }
    }

    // each part with the GLSL that Code2CADCore's SketchShader makes of it, for the page; the Mac app makes Metal of the same tree
    private static func withShaders(_ json: Data, code: String) -> Data {
        guard var object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return json }
        object["code"] = code
        guard var parts = object["parts"] as? [[String: Any]],
              let decoded = (try? JSONDecoder().decode(SketchTree.self, from: json))?.parts, decoded.count == parts.count else {
            return (try? JSONSerialization.data(withJSONObject: object)) ?? json
        }
        for i in parts.indices where decoded[i].opaque != true {
            let compiled = SketchShader.compile(decoded[i].node, for: .glsl)
            parts[i]["shader"] = ["source": compiled.source, "numbers": compiled.numbers.map(Double.init)] as [String: Any]
        }
        object["parts"] = parts
        return (try? JSONSerialization.data(withJSONObject: object)) ?? json
    }

    private func stopSketcher(_ live: Bool) {
        guard let old = sketchers[live] else { return }
        sketchers[live] = nil
        (old.process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        try? old.input.close()
        if old.process.isRunning { old.process.terminate() }
        for w in old.waiting { send(w.connection, 503, "text/plain", Data("no preview".utf8)) }
    }

    // MARK: - picking edges

    // The program builds the clicked part up to the edge step asked about, and answers with the rule that takes the
    // edges clicked. One at a time: a new click stops the one before.
    private func pick(_ asked: PickBody, _ connection: NWConnection) {
        stopPicking(409)
        // only the model's own program picks, and it may still be of the code before a constant changed
        guard stage != "code", codeError == nil, latest.differsOnlyInSizes(from: compiled) else { return send(connection, 409, "text/plain", Data("compiling".utf8)) }
        let sizes = SketchRequest(values: asked.values, defaults: latest.changes(from: compiled), only: [asked.pick.part])
        guard var lines = try? JSONEncoder().encode(sizes), let clicked = try? JSONEncoder().encode(asked.pick) else {
            return send(connection, 400, "text/plain", Data("bad request".utf8))
        }
        lines.append(0x0a)
        lines += clicked
        lines.append(0x0a)
        signal(SIGPIPE, SIG_IGN)
        pickers += 1
        let turn = pickers
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.currentDirectoryURL = project.folder
        setProgram(of: process, ["pick"])
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            queue.async { self.picked(data, turn) }
        }
        process.terminationHandler = { [self] _ in
            // its last line can still be on its way
            queue.asyncAfter(deadline: .now() + 0.5) { if self.picker?.turn == turn { self.stopPicking(500) } }
        }
        do {
            try process.run()
            picker = (turn, process, connection, Data())
            try input.fileHandleForWriting.write(contentsOf: lines)
            try input.fileHandleForWriting.close()
        } catch {
            stopPicking(500)
        }
    }

    private func picked(_ data: Data, _ turn: Int) {
        guard picker?.turn == turn, let process = picker?.process, !data.isEmpty else { return }
        picker?.output.append(data)
        let mark = Data("PICK\t".utf8)
        guard let output = picker?.output, let start = output.range(of: mark), let end = output[start.upperBound...].firstIndex(of: 0x0a),
              let connection = picker?.connection else { return }
        picker = nil
        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        send(connection, 200, "application/json", Data(output[start.upperBound..<end]))
    }

    private func stopPicking(_ status: Int) {
        guard let old = picker else { return }
        picker = nil
        (old.process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        if old.process.isRunning { old.process.terminate() }
        send(old.connection, status, "text/plain", Data((status == 409 ? "stopped" : "the program stopped without an answer").utf8))
    }

    // MARK: - tests of the parts

    private struct SimulationPage: Encodable {
        let file: SimulationFile
        let error: String?
        let tools: SimulationTools
        let folder: String  // where the tools are installed
        let install: String  // the same by hand
        let installing: String?
        let installFailure: String?
        let presets: [PartMaterial]
    }

    private func simulationPage() -> SimulationPage {
        var file = SimulationFile(), problem: String?
        do { file = try SimulationFile.load(project.folder) } catch { problem = "\(error)" }
        return SimulationPage(file: file, error: problem, tools: .find(), folder: SimulationTools.folder.path,
                              install: installCommand(), installing: installing(), installFailure: installFailure, presets: Material.presets.map(PartMaterial.init))
    }

    private func installCommand() -> String {
        let missing = SimulationTools.find().missing
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return (["make", "-C", quoted(code2cad.path)] + (missing.isEmpty ? ["simulation-tools"] : missing) + ["TOOLS=" + quoted(SimulationTools.folder.path)]).joined(separator: " ")
    }

    // Installs what is missing of Gmsh and CalculiX with the Makefile, once the person has agreed to it on the page
    private func install(_ connection: NWConnection) {
        func answer(_ status: Int, _ text: String) { send(connection, status, "text/plain; charset=utf-8", Data(text.utf8)) }
        let missing = SimulationTools.find().missing
        guard installer == nil, !missing.isEmpty else { return answer(200, "") }
        installFailure = nil
        let log = previews.appendingPathComponent("install.txt"), process = Process()
        do {
            try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let output = try FileHandle(forWritingTo: log)
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["make", "--silent", "-C", code2cad.path] + missing + ["TOOLS=\(SimulationTools.folder.path)"]
            process.standardOutput = output
            process.standardError = output
            process.terminationHandler = { [self] _ in queue.async { self.installed() } }
            try process.run()
            installer = (log, process, false)
            answer(200, "")
        } catch {
            answer(409, "The installation couldn't start: \(error.localizedDescription)")
        }
    }

    private func installed() {
        guard let done = installer else { return }
        installer = nil
        if done.process.terminationStatus != 0 || !SimulationTools.find().ready {
            // what is half there; a tool in place is whole
            for name in ["gmsh.part", "ccx.part"] { try? FileManager.default.removeItem(at: SimulationTools.folder.appendingPathComponent(name)) }
            if !done.stopped {
                let lines = ((try? String(contentsOf: done.log, encoding: .utf8)) ?? "").split(separator: "\n").filter { !$0.hasPrefix("PROGRESS\t") && !$0.hasPrefix("make: ***") }
                installFailure = lines.isEmpty ? "It stopped without saying why" : lines.suffix(3).joined(separator: "\n")
            }
        }
        try? FileManager.default.removeItem(at: done.log)
    }

    private func installing() -> String? {
        installer.map { run in
            let text = (try? String(contentsOf: run.log, encoding: .utf8)) ?? ""
            return text.split(separator: "\n").last { $0.hasPrefix("PROGRESS\t") }.map { String($0.dropFirst(9)) } ?? "Starting"
        }
    }

    // Where the shown model's exact parts are. An exact build writes them before it checks the parts against each
    // other, which can take minutes and which a test doesn't need, so one that has got that far will do
    private func exactFiles() -> URL? {
        guard shownCurrent, codeError == nil, let shown, let report = shownReport() else { return nil }
        if !report.draft { return stage == nil || stage == "check" ? shown.folder : nil }
        guard stage == "exact", let buildLog, let text = try? String(contentsOf: buildLog, encoding: .utf8) else { return nil }
        let written = text.split(separator: "\n").contains { $0.hasPrefix("PROGRESS\tchecks\t") || $0.hasPrefix("PROGRESS\trequirements\t") }
        return written ? buildFolder : nil
    }

    // `c2c simulate` in a process of its own, on copies of the part's files, so that the model can be rebuilt meanwhile
    private func simulate(_ id: String, _ connection: NWConnection) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard simulation == nil else { return refuse("Another test is running") }
        guard let command = ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"] else { return refuse("Start the viewer with letcad to run tests") }
        // the viewer is compiled from the current files with each project, c2c only by `make install`: after a `git pull` it can be older
        guard ProcessInfo.processInfo.environment["CODE2CAD_SIMULATES"] != nil else {
            return refuse("The letcad command is older than Studio and can't run tests. Run make install in \(code2cad.path), then start Studio again")
        }
        guard let file = try? SimulationFile.load(project.folder), let test = file.tests.first(where: { $0.id == id }) else { return refuse("The test isn't in simulation.json") }
        guard let exact = exactFiles(), let report = shownReport() else { return refuse("Wait for the exact model, then run it again") }
        let built = report.parts + report.references
        func material(_ part: Report.Part) -> SimulationMaterial? {
            part.material.map { SimulationMaterial($0.name, stiffness: $0.stiffness, strength: $0.strength, poisson: $0.poisson) } ?? file.materials[part.name]
        }
        guard let part = built.first(where: { $0.name == test.part }) else { return refuse("There is no part called \(test.part) in the model shown") }
        guard let made = material(part) else { return refuse("Choose what \(test.part) is made of") }
        guard test.clear == nil || built.contains(where: { $0.name == test.clear }) else { return refuse("There is no part called \(test.clear!) in the model shown") }

        simulations += 1
        let folder = previews.appendingPathComponent("simulate-\(simulations)"), log = folder.appendingPathComponent("steps.txt")
        let process = Process()
        do {
            let files = FileManager.default
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            func copy(_ part: Report.Part, _ name: String) throws -> (step: String, stl: String) {
                let step = part.file.replacingOccurrences(of: "stl/", with: "step/", options: .anchored).replacingOccurrences(of: ".stl", with: ".step", options: [.anchored, .backwards])
                try files.copyItem(at: exact.appendingPathComponent(step), to: folder.appendingPathComponent("\(name).step"))
                try files.copyItem(at: exact.appendingPathComponent(part.file), to: folder.appendingPathComponent("\(name).stl"))
                return ("\(name).step", folder.appendingPathComponent("\(name).stl").path)
            }
            let given = try copy(part, "given")
            let others = try built.filter { $0.name != test.part }.enumerated().map { i, other in
                let copied = try copy(other, "other-\(i)")
                return SimulationJob.Other(name: other.name, step: copied.step, stl: copied.stl, material: material(other))
            }
            let job = SimulationJob(step: given.step, stl: given.stl, others: others, test: test, material: made)
            try JSONEncoder().encode(job).write(to: folder.appendingPathComponent("job.json"))
            files.createFile(atPath: log.path, contents: nil)
            let output = try FileHandle(forWritingTo: log)
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = ["simulate", folder.path]
            process.standardOutput = output
            process.standardError = output
            process.terminationHandler = { [self] _ in queue.async { self.simulated(folder) } }
            try process.run()
            simulation = (id, folder, process)
            send(connection, 200, "application/json", Data("{\"result\":\"/preview/\(folder.lastPathComponent)/result.json\"}".utf8))
        } catch {
            try? FileManager.default.removeItem(at: folder)
            refuse("The test couldn't start: \(error.localizedDescription)")
        }
    }

    // Writes what a part is made of in its code, a ready material by its name or one with figures of its own. Answers
    // with the edit, for undo; 404 when the code has no place for it, and the page keeps it in simulation.json instead
    private func setMaterial(_ asked: MaterialRequest, _ connection: NWConnection) {
        func refuse(_ status: Int, _ text: String) { send(connection, status, "text/plain; charset=utf-8", Data(text.utf8)) }
        var wanted = asked.preset.flatMap { name in Material.presets.first { $0.code == name } }
        if let own = asked.custom {
            guard own.stiffness > 0, own.stiffness.isFinite, own.strength ?? 1 > 0, (0..<0.5).contains(own.poisson), !own.name.contains(where: \.isNewline) else { return refuse(400, "These figures can't be right") }
            wanted = .custom(own.name, stiffness: own.stiffness, strength: own.strength, poisson: own.poisson)
        }
        guard let wanted else { return refuse(400, "bad request") }
        guard shownCurrent, codeError == nil, let report = shownReport(), let part = (report.parts + report.references).first(where: { $0.name == asked.part }) else {
            return refuse(409, "Wait until the model is built, then choose it again")
        }
        guard let edit = MaterialCode.edit(texts(), owner: part.owner, now: part.material, to: wanted.code) else {
            return refuse(part.material == nil ? 404 : 409, "Studio can't change it where it is written. Change it in the code")
        }
        guard change(LinesEdit(file: edit.file, at: edit.at, remove: edit.remove, insert: edit.insert)) else { return refuse(409, "The code changed in the meantime") }
        send(connection, 200, "application/json", (try? JSONEncoder().encode(edit)) ?? Data())
    }

    // MARK: - changes to several files

    // every Swift file that is compiled with the model, by its path from the package's folder
    private func codeFiles() -> [String] {
        let folder = String(sources.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
        let inside = (try? FileManager.default.subpathsOfDirectory(atPath: sources.path)) ?? []
        return inside.filter { $0.hasSuffix(".swift") && !$0.hasPrefix(".") && !$0.contains("/.") }.sorted().map { "\(folder)/\($0)" }
    }

    // code2cad.json and simulation.json, by the same paths
    private func settingsFiles() -> [URL] { [Config.file(in: project.folder), SimulationFile.file(in: project.folder)] }
    private func fromRoot(_ file: URL) -> String { String(file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)) }

    // Gives a part another name wherever it is known by it, see Code2CADEditing. c2c works it out, as only that has the Swift
    // parser, and answers with the edits, for undo. Without `to` it only says whether the part can be renamed
    private func rename(_ asked: PartNameRequest, _ connection: NWConnection) {
        editing(connection, "rename", known: "CODE2CAD_RENAMES") { report, code, config, tests in
            RenameRequest(part: asked.part, to: asked.to, module: project.module, parts: (report.parts + report.references).map { .init(name: $0.name, owner: $0.owner) },
                          code: code, config: config, tests: tests, taken: libraryColorNames().globals)
        } done: { [self] (answer: RenameAnswer) in
            answer.problem ?? answer.rename.flatMap { change($0.edits, parts: $0.parts) }
        }
    }

    // A cube or a cylinder beside the model, in a file of its own. Without a shape it only says whether one can be added
    private func add(_ asked: NewPartRequest, _ connection: NWConnection) {
        editing(connection, "add", known: "CODE2CAD_ADDS") { report, code, config, _ in
            AddRequest(shape: asked.shape, name: asked.name, right: asked.right ?? 0, module: project.module, parts: (report.parts + report.references).map(\.name),
                       code: code, config: config, taken: libraryColorNames().globals)
        } done: { [self] (answer: AddAnswer) in
            answer.problem ?? answer.added.flatMap { change($0.edits, parts: [:]) }
        }
    }

    // Takes a part out with its file and all that goes by its name, or says what still uses it
    private func delete(_ part: String, _ connection: NWConnection) {
        editing(connection, "delete", known: "CODE2CAD_DELETES") { report, code, config, tests in
            DeleteRequest(part: part, module: project.module, parts: (report.parts + report.references).map { .init(name: $0.name, owner: $0.owner) }, printed: report.parts.map(\.name),
                          code: code, config: config, tests: tests)
        } done: { [self] (answer: DeleteAnswer) in
            // with a place in the code the page shows it, so it isn't only a text
            answer.place == nil ? answer.problem ?? answer.deleted.flatMap { change($0.edits, parts: [:]) } : nil
        }
    }

    // Makes a part one that is only shown, or one that is made again: `.ghost()` on its lines in the assembly
    private func reference(_ part: String, _ connection: NWConnection) {
        editing(connection, "reference", known: "CODE2CAD_REFERENCES") { report, code, config, tests in
            DeleteRequest(part: part, module: project.module, parts: (report.parts + report.references).map { .init(name: $0.name, owner: $0.owner) }, printed: report.parts.map(\.name),
                          code: code, config: config, tests: tests)
        } done: { [self] (answer: ReferenceAnswer) in
            answer.problem ?? answer.changed.flatMap { change($0.edits, parts: [:]) }
        }
    }

    // Moves a part: the numbers of the `.offset(…)` on its line in the assembly. Without `by` it only says how it can be moved
    private func move(_ asked: MovedPartRequest, _ connection: NWConnection) {
        editing(connection, "move", known: "CODE2CAD_MOVES", afterMove: true) { report, code, config, tests in
            MoveRequest(DeleteRequest(part: asked.part, module: project.module, parts: (report.parts + report.references).map { .init(name: $0.name, owner: $0.owner) }, printed: report.parts.map(\.name),
                                      code: code, config: config, tests: tests), by: asked.by)
        } done: { [self] (answer: MoveAnswer) in
            if let problem = answer.problem { return problem }
            guard let moved = answer.moved else { return nil }
            if let problem = change(moved.edits, parts: [:]) { return problem }
            movedCode = latest
            return nil
        }
    }

    // Another one of a part, beside it or mirrored, or a pattern of it, see Code2CADEditing
    private func copy(_ asked: CopyBody, _ connection: NWConnection) {
        editing(connection, "copy", known: "CODE2CAD_COPIES") { report, code, config, tests in
            let hasParts = (try? PackageInfo.load(root))?.target(at: sources)?.products.contains("Parts") == true
            let model = DeleteRequest(part: asked.part, module: project.module, parts: (report.parts + report.references).map { .init(name: $0.name, owner: $0.owner) }, printed: report.parts.map(\.name),
                                      code: code, config: config, tests: tests)
            return CopyRequest(asked.way, model: model, package: sameBytes("Package.swift").map { .init(path: $0.path, text: $0.text) }, hasParts: hasParts, taken: libraryColorNames().globals)
        } done: { [self] (answer: CopyAnswer) in
            answer.problem ?? answer.made.flatMap { change($0.edits, parts: [:]) }
        }
    }

    // `.chamfer(1, edges: .top)` at the end of the body of the struct that makes a part, for edges clicked on the model
    private func bevel(_ asked: BevelRequest, _ connection: NWConnection) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard EdgeStep.words.contains(asked.step) else { return refuse("Restart letcad: it is older than this page and doesn't know .\(asked.step) yet") }
        guard asked.size > 0, asked.size < 1000 else { return refuse("The size has to be above 0 and under 1000 mm, not \(asked.size)") }
        guard !(asked.rule ?? "").contains(where: \.isNewline) else { return refuse("The rule for these edges can't be written, choose others") }
        guard codeError == nil else { return refuse("The code has a mistake, fix that first") }
        guard shownCurrent else { return refuse("Wait until the model is built, then try again") }
        let files = codeFiles().compactMap(sameBytes)
        do {
            let made = try EdgeStep.edits(asked.step, asked.size, rule: asked.rule, named: asked.variable == true, below: asked.limit, to: asked.owner, in: files)
            if let problem = change(made.edits, parts: [:]) { return refuse(problem) }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(BevelAnswer(edits: made.edits, file: (made.file as NSString).lastPathComponent, find: made.call))) ?? Data())
        } catch { refuse("\(error)") }
    }

    // a file whose text is the same bytes again when it's written
    private func sameBytes(_ path: String) -> (path: String, text: String)? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(path)), let text = String(data: data, encoding: .utf8), Data(text.utf8) == data else { return nil }
        return (path, text)
    }

    // `.cut(on: .front) { Circle(d: 5) }` at the end of the body of the struct that makes a part, for a place clicked on the model.
    // Without a hole it only says what the page needs to know of the code to place one
    private func hole(_ asked: HoleRequest, _ connection: NWConnection) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard codeError == nil else { return refuse("The code has a mistake, fix that first") }
        guard shownCurrent else { return refuse("Wait until the model is built, then try again") }
        let files = codeFiles().compactMap(sameBytes)
        do {
            guard let hole = asked.hole else {
                return send(connection, 200, "application/json", try JSONEncoder().encode(HoleStep.look(asked.owner, in: files)))
            }
            let hasParts = (try? PackageInfo.load(root))?.target(at: sources)?.products.contains("Parts") == true
            let made = try HoleStep.edits(hole, to: asked.owner, in: files, package: sameBytes("Package.swift"), hasParts: hasParts)
            if let problem = change(made.edits, parts: [:]) { return refuse(problem) }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(BevelAnswer(edits: made.edits, file: (made.file as NSString).lastPathComponent, find: made.find))) ?? Data())
        } catch { refuse("\(error)") }
    }

    // a sketch drawn on a face and extruded, at the end of the body of the struct that makes the part, see DrawStep
    private func draw(_ asked: DrawRequest, _ connection: NWConnection) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard codeError == nil else { return refuse("The code has a mistake, fix that first") }
        guard shownCurrent else { return refuse("Wait until the model is built, then try again") }
        do {
            let made = try DrawStep.edits(asked.drawing, to: asked.owner, in: codeFiles().compactMap(sameBytes))
            if let problem = change(made.edits, parts: [:]) { return refuse(problem) }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(BevelAnswer(edits: made.edits, file: (made.file as NSString).lastPathComponent, find: made.find))) ?? Data())
        } catch { refuse("\(error)") }
    }

    // A face pulled out or pushed in alone, see PullStep. Without a face it says what in the code may move the one made on that line
    private func pull(_ asked: PullRequest, _ connection: NWConnection) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard codeError == nil else { return refuse("The code has a mistake, fix that first") }
        guard shownCurrent else { return refuse("Wait until the model is built, then try again") }
        let files = codeFiles().compactMap(sameBytes)
        do {
            guard let face = asked.face else {
                var answer = PullAnswer(numbers: PullStep.numbers(file: asked.file, line: asked.line, owner: asked.owner, in: texts().sorted { $0.key < $1.key }.map { ($0.key, $0.value) }))
                do { answer.look = try HoleStep.look(asked.owner, in: files) } catch { answer.problem = "\(error)" }
                return send(connection, 200, "application/json", try JSONEncoder().encode(answer))
            }
            let made = try PullStep.edits(face, to: asked.owner, in: files)
            if let problem = change(made.edits, parts: [:]) { return refuse(problem) }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(BevelAnswer(edits: made.edits, file: (made.file as NSString).lastPathComponent, find: made.find))) ?? Data())
        } catch { refuse("\(error)") }
    }

    // The number clicked in the code gets a name, see NameStep. Without one it says what it could be called, and where else it is
    private func name(_ asked: NameRequest, _ connection: NWConnection) {
        let folder = fromRoot(sources) + "/", files = codeFiles().compactMap(sameBytes)
        let place = NameStep.Place(file: folder + asked.file, line: asked.line, column: asked.column)
        do {
            guard let name = asked.name else {
                return send(connection, 200, "application/json", try JSONEncoder().encode(NameStep.look(place, in: files)))
            }
            let made = try NameStep.edits(place, name: name, slider: asked.slider == true, also: asked.also ?? [], in: files)
            if let problem = change(made.edits, parts: [:]) { throw ConfigError(problem) }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(BevelAnswer(edits: made.edits, file: (made.file as NSString).lastPathComponent, find: made.find))) ?? Data())
        } catch { send(connection, 409, "text/plain; charset=utf-8", Data("\(error)".utf8)) }
    }

    // A language model writes or changes the code, see Asker. The page has saved what was typed first
    private func ask(_ prompt: String, _ connection: NWConnection) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard !prompt.allSatisfy(\.isWhitespace), prompt.count < 20_000 else { return refuse("Say what you want in a few words") }
        guard !asker.isWorking else { return refuse("It is still writing") }
        let folder = fromRoot(sources)
        var files: [String: String] = [:]
        for path in codeFiles() where (path as NSString).lastPathComponent != "main.swift" {
            // only what is the same bytes again when it's written
            guard let data = try? Data(contentsOf: root.appendingPathComponent(path)), let text = String(data: data, encoding: .utf8), Data(text.utf8) == data else { return refuse("\((path as NSString).lastPathComponent) can't be read") }
            files[String(path.dropFirst(folder.count + 1))] = text
        }
        asker.start(prompt, files, project: project, code2cad: code2cad, folder: folder, scratch: previews)
        send(connection, 200, "application/json", Data("{}".utf8))
    }

    // asks c2c with what the model's files say now. done: makes the changes, and says what is wrong
    private func editing<Request: Encodable, Answer: Codable & Sendable>(_ connection: NWConnection, _ word: String, known: String, afterMove: Bool = false,
                                                                         _ request: (Report, [RenameRequest.File], RenameRequest.File?, RenameRequest.File?) -> Request, done: @escaping @Sendable (Answer) -> String?) {
        func refuse(_ text: String) { send(connection, 409, "text/plain; charset=utf-8", Data(text.utf8)) }
        guard let command = ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"] else { return refuse("Start the viewer with letcad to \(word) parts") }
        guard ProcessInfo.processInfo.environment[known] != nil else {
            return refuse("The letcad command is older than Studio. Run make install in \(code2cad.path), then start Studio again")
        }
        guard codeError == nil else { return refuse("The code has a mistake, fix that first") }
        // moving a part changes nothing else, so the parts shown before are those of the code after it
        guard shownCurrent || afterMove && movedCode == latest, let report = shownReport() else { return refuse("Wait until the model is built, then try again") }
        func file(_ path: String) -> RenameRequest.File? {
            // only what is the same bytes again when it's written
            guard let data = try? Data(contentsOf: root.appendingPathComponent(path)), let text = String(data: data, encoding: .utf8), Data(text.utf8) == data else { return nil }
            return .init(path: path, text: text)
        }
        let paths = codeFiles(), code = paths.compactMap(file)
        guard code.count == paths.count else { return refuse("A Swift file can't be read") }
        let settings = settingsFiles().map { file(fromRoot($0)) }
        guard let asked = try? JSONEncoder().encode(request(report, code, settings[0], settings[1])) else { return refuse("That can't be worked out") }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let answer = Self.ask(command, word, asked).flatMap { try? JSONDecoder().decode(Answer.self, from: $0) }
            queue.async { [self] in
                guard let answer else { return send(connection, 409, "text/plain; charset=utf-8", Data("That couldn't be worked out".utf8)) }
                if let problem = done(answer) { return send(connection, 409, "text/plain; charset=utf-8", Data(problem.utf8)) }
                send(connection, 200, "application/json", (try? JSONEncoder().encode(answer)) ?? Data())
            }
        }
    }

    private static func ask(_ command: String, _ word: String, _ asked: Data) -> Data? {
        signal(SIGPIPE, SIG_IGN)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = [word]
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        guard (try? process.run()) != nil else { return nil }
        try? input.fileHandleForWriting.write(contentsOf: asked)  // it reads all of it before it answers
        try? input.fileHandleForWriting.close()
        let answer = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return answer
    }

    // All the files or none, and only the model's own; says what is wrong. parts: the names of parts it changes, for the
    // ones that are shown alone
    private func change(_ edits: [FileEdit], parts: [String: String]) -> String? {
        let mine = Set(codeFiles() + settingsFiles().map(fromRoot) + ["Package.swift"])  // a hole may need letCAD's Parts
        let top = fromRoot(sources)
        // also one that its last file was just deleted from
        func isFolder(_ path: String) -> Bool {
            var isOne: ObjCBool = false
            return (path == top || path.hasPrefix(top + "/")) && !path.split(separator: "/").contains("..") && FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path, isDirectory: &isOne) && isOne.boolValue
        }
        let allowed = edits.allSatisfy { edit in
            if edit.before.isEmpty {  // a new file, beside the others
                return isFolder((edit.file as NSString).deletingLastPathComponent) && (edit.file as NSString).lastPathComponent.wholeMatch(of: /\w+\.swift/) != nil
            }
            return mine.contains(edit.file) && edit.to.map { to in
                edit.file != "Package.swift" && edit.file.hasSuffix(".swift") && (to as NSString).deletingLastPathComponent == (edit.file as NSString).deletingLastPathComponent
                    && (to as NSString).lastPathComponent.wholeMatch(of: /\w+\.swift/) != nil
            } ?? true
        }
        guard allowed else { return "A file changed its name in the meantime" }
        do { try apply(edits, in: root) } catch { return "\(error)" }
        focus = focus.map { Set($0.map { parts[$0] ?? $0 }) }
        code = codeDates()
        codeChanged()
        return nil
    }

    // only the answer is kept, for the page to load; the mesh and the solver's files are large
    private func simulated(_ folder: URL) {
        guard simulation?.folder == folder else { return }
        simulation = nil
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name != "result.json" {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private func simulating() -> Simulating? {
        simulation.map { run in
            let text = (try? String(contentsOf: run.folder.appendingPathComponent("steps.txt"), encoding: .utf8)) ?? ""
            let step = text.split(separator: "\n").last { $0.hasPrefix("PROGRESS\t") }?.dropFirst(9)
            return Simulating(id: run.id, step: step.map(String.init) ?? "Starting", answers: text.split(separator: "\n").count { $0.hasPrefix("ANSWER\t") })
        }
    }

    // MARK: - http

    private func receive(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [self] data, _, done, error in
            let all = earlier + (data ?? Data())
            guard error == nil, all.count < 1 << 20 else { return connection.cancel() }  // a whole file and its earlier text
            if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                var headers: [String: String] = [:]
                for line in head.dropFirst() {
                    let pair = line.split(separator: ":", maxSplits: 1)
                    if pair.count == 2 { headers[pair[0].lowercased()] = pair[1].trimmingCharacters(in: .whitespaces) }
                }
                let body = all[end.upperBound...]
                if body.count >= Int(headers["content-length"] ?? "") ?? 0 {
                    return answer(connection, head[0].components(separatedBy: " "), headers, Data(body))
                }
            }
            done ? connection.cancel() : receive(connection, all)
        }
    }

    private func answer(_ connection: NWConnection, _ request: [String], _ headers: [String: String], _ body: Data) {
        // other websites must not be able to reach the server through the browser
        guard request.count >= 2, WebAddress(port: port).allows(host: headers["host"], origin: headers["origin"]) else {
            return send(connection, 403, "text/plain", Data("forbidden".utf8))
        }
        let path = request[1].components(separatedBy: "?")[0]
        switch (request[0], path) {
        case ("GET", "/state"):
            draftBuilt()
            refresh()
            let report = shownReport()
            let state = State(building: stage, error: codeError ?? failure, base: report == nil ? nil : shown?.base, report: report, version: news.version,
                              code: code.values.reduce(0) { $0 + $1.timeIntervalSince1970 }, current: shownCurrent, steps: steps(), focus: focus?.sorted(), colors: latest.colors, changes: readyChanges() != nil, testable: exactFiles() != nil, simulating: simulating(), installing: installing())
            send(connection, 200, "application/json", (try? JSONEncoder().encode(state)) ?? Data())
        // answered when the state is newer than the version known, or after the seconds asked for
        case ("GET", "/changed"):
            let asked = URLComponents(string: request[1])?.queryItems ?? []
            func number(_ name: String) -> Double? { asked.first { $0.name == name }?.value.flatMap(Double.init) }
            news.wait(known: number("version").flatMap(Int.init(exactly:)), seconds: min(max(number("seconds") ?? 10, 0), 30)) { [self] in
                send(connection, 200, "application/json", Data("{}".utf8))
            }
            watchDraft()
        case ("GET", "/folders"):
            let folders = Folders(current: project.folder.standardizedFileURL.path, top: modelTree(top), changes: gitStatus(top))
            send(connection, 200, "application/json", (try? JSONEncoder().encode(folders)) ?? Data())
        case ("GET", "/file"):
            // any code file in the tree, shown read-only beside the model's own
            let asked = URLComponents(string: request[1])?.queryItems?.first { $0.name == "path" }?.value
            let file = asked.map { URL(fileURLWithPath: $0).standardizedFileURL }
            guard let file, !file.path.contains("/."), file.path.hasPrefix(top.standardizedFileURL.path + "/"), treeFiles.contains(file.pathExtension),
                  let text = try? String(contentsOf: file, encoding: .utf8) else {
                return send(connection, 404, "text/plain", Data("not found".utf8))
            }
            send(connection, 200, "text/plain; charset=utf-8", Data(text.utf8))
        case ("GET", "/inside"):
            // the code of a part that comes from letCAD's Parts library, shown read-only beside the model's own
            let part = URLComponents(string: request[1])?.queryItems?.first { $0.name == "part" }?.value ?? ""
            let owner = shownReport().flatMap { report in (report.parts + report.references).first { $0.name == part }?.owner }
            let found = LibraryCode.find(part, owner: owner, model: texts().filter { $0.key.hasSuffix(".swift") }.sorted { $0.key < $1.key }.map(\.value), library: partsLibrary())
            send(connection, 200, "application/json", found.flatMap { try? JSONEncoder().encode($0) } ?? Data("null".utf8))
        case ("GET", "/thumbnail"):
            Thumbnail.answer(request[1], under: top) { [self] png in
                send(connection, png == nil ? 404 : 200, png == nil ? "text/plain" : "image/png", png ?? Data("no picture".utf8))
            }
        case ("POST", "/open"):
            guard headers["content-type"] == "application/json", let path = try? JSONDecoder().decode([String: String].self, from: body)["path"],
                  ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"] != nil else {
                return send(connection, 400, "text/plain", Data("not a model".utf8))
            }
            open(URL(fileURLWithPath: path), connection)
        case ("POST", "/open/start"):
            guard headers["content-type"] == "application/json", ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"] != nil else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            guard opening == nil else { return send(connection, 409, "text/plain", Data("another model is being opened".utf8)) }
            closing = true
            send(connection, 200, "application/json", Data("{}".utf8))
            leave()
        case ("POST", "/open/choose"):
            guard headers["content-type"] == "application/json" else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            DispatchQueue.global().async { [self] in
                send(connection, 200, "application/json", (try? JSONEncoder().encode(chooseFolder())) ?? Data())
            }
        case ("GET", "/recent"):
            let current = project.folder.standardizedFileURL.path
            send(connection, 200, "application/json", (try? JSONEncoder().encode(NewProject.recent(code2cad: code2cad).filter { $0.path != current })) ?? Data())
        case ("POST", "/reveal"):
            // a file or folder of the tree, selected in a window of the file manager
            let asked = (try? JSONDecoder().decode([String: String].self, from: body))?["path"].map { URL(fileURLWithPath: $0).standardizedFileURL }
            guard headers["content-type"] == "application/json", let asked, !asked.path.contains("/."),
                  asked.path == top.standardizedFileURL.path || asked.path.hasPrefix(top.standardizedFileURL.path + "/"),
                  FileManager.default.fileExists(atPath: asked.path) else {
                return send(connection, 404, "text/plain", Data("not found".utf8))
            }
            Desktop.reveal(asked)
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("GET", "/code"):
            let git = gitLines()
            let files = code.keys.sorted().compactMap { name in
                (try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)).map { Source(name: name, text: $0, git: git?[name] ?? git.map { _ in GitLines() }) }
            }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(files)) ?? Data())
        case ("GET", "/view"):
            // what the page shows beside the model, worked out in Code2CADCore as the Mac app does
            send(connection, 200, "application/json", (try? JSONEncoder().encode(viewState())) ?? Data())
        case ("POST", "/steps"):
            // what each part's code does, step by step; with the code as it is typed, which the files don't have yet
            guard let asked = try? JSONDecoder().decode(StepsRequest.self, from: body) else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            var texts = asked.typed.filter { code[$0.key] != nil }
            for name in code.keys where name.hasSuffix(".swift") && texts[name] == nil { texts[name] = try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8) }
            let layers = (shownReport()?.layers ?? []).map { (label: $0.label, file: $0.file, find: $0.find) }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(CodeSteps.parts(texts: texts, layers: layers))) ?? Data())
        case ("GET", "/fits"):
            let gap = URLComponents(string: request[1])?.queryItems?.first { $0.name == "gap" }?.value.flatMap(Double.init)
            guard let clearance = shownReport()?.clearance else { return send(connection, 200, "application/json", Data("null".utf8)) }
            let fits = clearance.fits.map { FitList.Fit(a: $0.a, b: $0.b, kind: $0.kind, distance: $0.distance, volume: $0.volume, points: $0.points, file: $0.file, expected: $0.expected, depth: $0.depth) }
            let summary = FitList.summary(fits, gap: gap, buildGap: clearance.gap, reach: clearance.reach)
            send(connection, 200, "application/json", (try? JSONEncoder().encode(summary)) ?? Data())
        case ("POST", "/complete"):
            guard let asked = try? JSONDecoder().decode(CompleteRequest.self, from: body) else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            let others = code.keys.sorted().filter { $0 != asked.file && $0.hasSuffix(".swift") }
                .compactMap { try? String(contentsOf: sources.appendingPathComponent($0), encoding: .utf8) }
            let answer = Completion.suggest(asked.text, caret: asked.caret, texts: [asked.text] + others, symbols: shapeSymbols())
            send(connection, 200, "application/json", answer.flatMap { try? JSONEncoder().encode($0) } ?? Data("null".utf8))
        case ("POST", "/colors"):
            // what each name of the code is, for its colour as in Xcode
            guard let asked = try? JSONDecoder().decode(ColorsRequest.self, from: body) else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            let spans = SwiftColors.spans(asked.text, names: colorNames(besides: asked.file))
            send(connection, 200, "application/json", (try? JSONEncoder().encode(spans)) ?? Data())
        case ("GET", "/colors/names"):
            // letCAD's names for the Mac app, which colours the code itself
            send(connection, 200, "application/json", (try? JSONEncoder().encode(libraryColorNames())) ?? Data())
        case ("POST", "/rule/call"):
            // the rounding or chamfer the caret is in, for ⌥-click
            guard let asked = try? JSONDecoder().decode(RuleCallRequest.self, from: body) else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            let call = EdgeRules.call(in: asked.text, at: asked.caret)
            send(connection, 200, "application/json", call.flatMap { try? JSONEncoder().encode($0) } ?? Data("null".utf8))
        case ("POST", "/rule/edit"):
            // where the rule the program found goes in the code
            guard let asked = try? JSONDecoder().decode(RuleEditRequest.self, from: body) else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            let edit = EdgeRules.edit(asked.text, rule: asked.rule, call: asked.call, selection: asked.selection)
            send(connection, 200, "application/json", (try? JSONEncoder().encode(edit)) ?? Data())
        case ("GET", "/shapes"):
            // the LetCAD library's sources, for completion in the viewer's code
            let folder = letCAD
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
            let files = names.compactMap { name in
                (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)).map { ["name": name, "text": $0] }
            }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(files)) ?? Data())
        case ("POST", "/numbers"):
            guard headers["content-type"] == "application/json", let edits = try? JSONDecoder().decode([NumberEdit].self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            let done = change(edits)
            send(connection, done ? 200 : 409, "application/json", Data("{}".utf8))
        case ("POST", "/text"):
            guard headers["content-type"] == "application/json", let edit = try? JSONDecoder().decode(TextEdit.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            let now = code[edit.file] == nil ? nil : try? String(contentsOf: sources.appendingPathComponent(edit.file), encoding: .utf8)
            guard let now, now == edit.old, write(edit.new, to: edit.file) else { return send(connection, 409, "application/json", Data("{}".utf8)) }
            code = codeDates()
            codeChanged()
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/lines"):
            guard headers["content-type"] == "application/json", let edit = try? JSONDecoder().decode(LinesEdit.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            send(connection, change(edit) ? 200 : 409, "application/json", Data("{}".utf8))
        case ("POST", "/build"):
            guard headers["content-type"] == "application/json", let values = try? JSONDecoder().decode([String: Double].self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            rebuild(values)
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/check"):
            guard headers["content-type"] == "application/json" else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            check()
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/focus"):
            // the parts the next builds make, or null for all; the whole model is built again only if a focused build replaced it
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(FocusRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            let before = focus
            focus = asked.parts.map { Set($0) }
            if focus != before { dropNudges() }
            if focus == nil, builtFocus != nil { rebuild(values) }
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/sketch"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(SketchBody.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            sketch(asked, connection)  // answers when the program has described the model
        case ("POST", "/pick"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(PickBody.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            pick(asked, connection)  // answers when the program has found the edges
        case ("GET", "/simulation"):
            // the tests in simulation.json, and whether Gmsh and CalculiX are here
            send(connection, 200, "application/json", (try? JSONEncoder().encode(simulationPage())) ?? Data())
        case ("POST", "/simulation"):
            // saved only if the file still says what the page read
            guard headers["content-type"] == "application/json", let edit = try? JSONDecoder().decode(SimulationEdit.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            guard let now = try? SimulationFile.load(project.folder), now == edit.old, (try? edit.new.save(project.folder)) != nil else {
                return send(connection, 409, "text/plain", Data("simulation.json was changed elsewhere".utf8))
            }
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/material"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(MaterialRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            setMaterial(asked, connection)
        case ("POST", "/rename"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(PartNameRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            rename(asked, connection)
        case ("POST", "/add"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(NewPartRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            add(asked, connection)
        case ("POST", "/delete"):
            guard headers["content-type"] == "application/json", let part = try? JSONDecoder().decode([String: String].self, from: body)["part"] else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            delete(part, connection)
        case ("POST", "/reference"):
            guard headers["content-type"] == "application/json", let part = try? JSONDecoder().decode([String: String].self, from: body)["part"] else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            reference(part, connection)
        case ("POST", "/move"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(MovedPartRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            move(asked, connection)
        case ("POST", "/copy"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(CopyBody.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            copy(asked, connection)
        case ("POST", "/bevel"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(BevelRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            bevel(asked, connection)
        case ("POST", "/hole"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(HoleRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            hole(asked, connection)
        case ("POST", "/draw"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(DrawRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            draw(asked, connection)
        case ("POST", "/pull"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(PullRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            pull(asked, connection)
        case ("POST", "/name"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(NameRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            name(asked, connection)
        case ("POST", "/edits"):
            // undoes such a change, or makes it again
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(EditsRequest.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            let problem = change(asked.back ? asked.edits.map(\.reversed) : asked.edits, parts: asked.parts)
            send(connection, problem == nil ? 200 : 409, "text/plain; charset=utf-8", Data((problem ?? "").utf8))
        // the page then shows no Ask, see WebAddress
        case _ where (path == "/ask" || path.hasPrefix("/ask/")) && WebAddress(port: port).isPublic:
            send(connection, 404, "text/plain", Data("not here".utf8))
        case ("GET", "/ask"):
            asker.page { [self] page in send(connection, 200, "application/json", (try? JSONEncoder().encode(page)) ?? Data()) }
        case ("POST", "/ask"):
            guard headers["content-type"] == "application/json", let prompt = try? JSONDecoder().decode([String: String].self, from: body)["prompt"] else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            ask(prompt, connection)
        case ("POST", "/ask/stop"), ("POST", "/ask/clear"):
            guard headers["content-type"] == "application/json" else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            path == "/ask/stop" ? asker.stop() : asker.clear()
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/ask/settings"):
            guard headers["content-type"] == "application/json", let asked = try? JSONDecoder().decode(Asker.Change.self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            asker.change(asked) { [self] problem in send(connection, problem == nil ? 200 : 409, "text/plain; charset=utf-8", Data((problem ?? "").utf8)) }
        case ("GET", "/ask/models"):
            asker.models { [self] names, problem in
                problem.map { send(connection, 409, "text/plain; charset=utf-8", Data($0.utf8)) } ?? send(connection, 200, "application/json", (try? JSONEncoder().encode(names)) ?? Data())
            }
        case ("POST", "/simulate"):
            guard headers["content-type"] == "application/json", let id = try? JSONDecoder().decode([String: String].self, from: body)["id"] else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            simulate(id, connection)  // answers with where the result will be, once /state has no test under way
        case ("POST", "/simulation/install"):
            guard headers["content-type"] == "application/json" else { return send(connection, 400, "text/plain", Data("bad request".utf8)) }
            install(connection)
        case ("POST", "/simulation/install/stop"):
            installer?.stopped = true
            installer?.process.terminate()
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/simulate/stop"):
            simulation?.process.terminate()
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/nudge"):
            guard headers["content-type"] == "application/json", let keys = try? JSONDecoder().decode([String].self, from: body), let key = keys.first else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            startNudge(key, next: Array(keys.dropFirst()), connection)  // answers when both drafts are built
        case ("GET", _):
            serve(connection, path)
        default:
            send(connection, 404, "text/plain", Data("not found".utf8))
        }
    }

    private func serve(_ connection: NWConnection, _ path: String) {
        guard let (file, type) = Served.file(path, out: project.folder.appendingPathComponent("out"), previews: previews, viewer: viewer),
              let data = currentExport(file, colors: latest.colors) ?? (try? Data(contentsOf: file)) else {
            return send(connection, 404, "text/plain", Data("not found".utf8))
        }
        send(connection, 200, type, data)
    }

    private func send(_ connection: NWConnection, _ status: Int, _ type: String, _ data: Data) {
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(data.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, contentContext: .finalMessage, completion: .contentProcessed { _ in connection.cancel() })
    }
}

// which file a request's path is for, and its type; nil for anything outside the three folders. /out/ and /preview/ are the
// model's, so the page can't have folders of those names
enum Served {
    private static let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "stl": "model/stl", "step": "model/step", "3mf": "model/3mf", "json": "application/json"]

    static func file(_ path: String, out: URL, previews: URL, viewer: URL) -> (file: URL, type: String)? {
        // files are named after their part, so "mount screws" is asked for as mount%20screws. Decoded once, before the checks
        guard let path = path.removingPercentEncoding else { return nil }
        let (base, rest): (URL, String)
        if path.hasPrefix("/out/") {
            (base, rest) = (out, String(path.dropFirst(5)))
        } else if path.hasPrefix("/preview/") {
            (base, rest) = (previews, String(path.dropFirst(9)))
        } else {
            (base, rest) = (viewer, path == "/" ? "index.html" : String(path.dropFirst()))
        }
        let folder = base.standardizedFileURL  // the file is compared to it, both without /private
        let file = folder.appendingPathComponent(rest).standardizedFileURL
        guard !rest.contains(".."), !rest.contains("\0"), file.path.hasPrefix(folder.path + "/"), let type = types[file.pathExtension] else { return nil }
        return (file, type)
    }
}

private struct CompleteRequest: Decodable {
    let file, text: String
    let caret: Int  // UTF-16, from 0
}

private struct PartNameRequest: Decodable {
    let part: String
    let to: String?
}

private struct CopyBody: Decodable {
    let part: String
    let way: CopyRequest.Way
}

private struct NewPartRequest: Decodable {
    let shape: AddRequest.Shape?
    let name: String?
    let right: Double?
}

private struct BevelRequest: Decodable {
    let owner, step: String
    let size: Double
    let rule: String?  // none for all the edges, or no side left open
    let limit: Double?  // the size has to stay below it
    let variable: Bool?  // its size gets a name and a slider
}

private struct MovedPartRequest: Decodable {
    let part: String
    let by: [Double]?  // x, y and z in mm
}

private struct HoleRequest: Decodable {
    let owner: String
    let hole: HoleStep.Hole?
}

private struct DrawRequest: Decodable {
    let owner: String
    let drawing: DrawStep.Drawing
}

private struct PullRequest: Decodable {
    let owner: String
    let file: String?
    let line: Int?  // from 1
    let face: PullStep.Face?
}

private struct PullAnswer: Encodable {
    let numbers: [PullStep.Number]
    var look: HoleStep.Look?
    var problem: String?  // why the face can't go alone
}

private struct NameRequest: Decodable {
    let file: String
    let line, column: Int
    let name: String?
    let slider: Bool?
    let also: [NameStep.Place]?
}

private struct BevelAnswer: Encodable {
    let edits: [FileEdit]
    let file, find: String
}

private struct EditsRequest: Decodable {
    let edits: [FileEdit]
    let parts: [String: String]
    let back: Bool
}

private struct MaterialRequest: Decodable {
    let part: String
    let preset: String?
    let custom: SimulationMaterial?
}

private struct SimulationEdit: Decodable {
    let old, new: SimulationFile
}

private struct StepsRequest: Decodable {
    let typed: [String: String]  // file: its text, for those with typing that isn't saved
}

private struct ColorsRequest: Decodable {
    let file, text: String
}

private struct RuleCallRequest: Decodable {
    let text: String
    let caret: Int
}

private struct RuleEditRequest: Decodable {
    let text, rule: String
    let call: Int?  // where the call clicked for starts
    let selection: [Int]  // the caret, or the rule written there by the click before
}

// a click on the model: the sizes shown, and where
private struct PickBody: Decodable {
    struct Pick: Codable {
        let file: String?  // the edge step's file and line, or nil for the part as it's made
        let line: Int?
        let part: String
        let points: [[Double]]
        let reach: Double
        let makes: Bool?  // which line made the face clicked, instead of an edge rule
    }
    let values: [String: Double]
    let pick: Pick
}

// the preview asked for: the sizes shown, and the files typed in and not saved
private struct SketchBody: Decodable {
    let values: [String: Double]
    let drafts: [String: String]?
}

// a line to the preview process: the sizes, and defaults newer than its program
private struct SketchRequest: Encodable {
    let values, defaults: [String: Double]
    let only: [String]?  // the focused parts, so a focused model is described alone, as it's built alone
    var numbers: [String: String]? = nil  // told to the live program, by their place in the code
}

// the answer to /open
private struct Opened: Encodable {
    let name: String
    let same: Bool  // it is the model shown already
}

private struct Folders: Codable {
    let current: String
    let top: Folder?
    var changes: [String: String]? = nil  // path: M changed, A added, U not in git yet, D deleted
}

extension Server {
    // A model of the tree, or any folder: its models are looked for beside the server's queue, as a large folder takes a while
    fileprivate func open(_ folder: URL, _ connection: NWConnection) {
        DispatchQueue.global().async { [self] in
            let found = Result { try modelToOpen(folder) }
            queue.async { [self] in
                switch found {
                case .failure(let error): send(connection, 422, "text/plain", Data("\(error)".utf8))
                case .success(nil): send(connection, 422, "text/plain", Data("there is no Swift package with a model in it".utf8))
                case .success(let found?): open(found.project.folder, top: found.top, connection)
                }
            }
        }
    }

    private func open(_ model: URL, top newTop: URL?, _ connection: NWConnection) {
        guard opening == nil, !closing else { return send(connection, 409, "text/plain", Data("another model is being opened".utf8)) }
        let newTop = newTop ?? (isInside(model, top) ? top : nil)  // the tree stays when the model is in it
        let same = model.standardizedFileURL.path == project.folder.standardizedFileURL.path
        send(connection, 200, "application/json", (try? JSONEncoder().encode(Opened(name: model.lastPathComponent, same: same))) ?? Data())
        if same { given = newTop; return }  // only the tree changes
        (opening, openingTop) = (model, newTop)
        leave()
    }

    // gives the port away, once the page has its answer
    private func leave() {
        queue.asyncAfter(deadline: .now() + 0.2) { [self] in
            compiler?.terminate()
            stopLiveCompiler()
            child?.terminate()
            simulation?.process.terminate()
            asker.stop()
            asker.stopLooking()
            listener?.cancel()
        }
    }

    // c2c's start page takes the port, for a new project or an example
    fileprivate func toStartPage() -> Never {
        let command = ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"]!
        become(command, ["view", "--choose", "\(port)", "--no-open", keepPort])
        print("FAILED: could not start \(command)")
        exit(1)
    }

    // c2c's start page takes the port, compiles the model and becomes its viewer
    fileprivate func switchTo(_ model: URL) -> Never {
        let command = ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"]!
        let from = openingTop.map { ["--from", $0.path] } ?? []
        become(command, ["view", "--choose"] + from + ["--open", model.path, "\(port)", "--no-open", keepPort])
        print("FAILED: could not start \(command)")
        exit(1)
    }
}
