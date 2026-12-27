import Foundation

// Whether new files of a model compile, without running anything of them: Swift only reads them, against the modules that the
// model's own build left. That takes a second, so an answer can be put right before anyone sees it
public struct AskCheck: Sendable {
    let modules, bridge: URL  // letCAD's and OCCTSwift's
    let named: String?

    public init(_ project: Project) {
        let build = project.harness.appendingPathComponent(".build")
        modules = build.appendingPathComponent("debug")
        bridge = build.appendingPathComponent("checkouts/OCCTSwift/Sources/OCCTBridge/include/module.modulemap")
        named = (try? Config.load(project.folder))?.model
    }

    // What is wrong, or nothing. files: all of the model's, by name; folder: one to write them in, removed after
    public func problems(_ files: [String: String], in folder: URL) throws -> [String] {
        let found = Self.problems(files, named: named)
        let compiled = try compile(files, in: folder)
        return compiled + found
    }

    // what Swift doesn't mind and Studio does: which model it is, and the comments that make sliders
    static func problems(_ files: [String: String], named: String?) -> [String] {
        let top = files.filter { !$0.key.contains("/") }
        var problems: [String] = []
        do {
            let root = try ModelRoot.find(in: top, named: named)
            if root == nil { problems.append("There is no `struct Name: Solid` or `Assembly` for Studio to show") }
            let scan = scanSizes(top)
            problems += scan.problems
            if case .solid = root { problems += scan.marks.filter(\.owner.isEmpty).map { "\($0.file), line \($0.line + 1): put the size \($0.field) in a struct" } }
            problems += scan.marks.filter { !$0.toggle && $0.choices == nil && !($0.min...$0.max).contains($0.value) }.map { "\($0.file), line \($0.line + 1): \($0.field) isn't in its range" }
        } catch { problems.append("\(error)") }
        return problems
    }

    private func compile(_ files: [String: String], in folder: URL) throws -> [String] {
        let disk = FileManager.default
        // an example opened ready compiles them meanwhile, see ReadyExamples
        let libraries = ["LetCAD.swiftmodule", "Modules/LetCAD.swiftmodule"].map { modules.appendingPathComponent($0).path }, patience = Date() + 300
        while !libraries.contains(where: disk.fileExists), Date() < patience, !Task.isCancelled { Thread.sleep(forTimeInterval: 0.5) }
        defer { try? disk.removeItem(at: folder) }
        for (name, text) in files {
            let file = folder.appendingPathComponent(name)
            try disk.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        let log = folder.appendingPathComponent("log.txt")
        disk.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.currentDirectoryURL = folder
        process.arguments = ["swiftc", "-typecheck", "-parse-as-library", "-swift-version", "6", "-module-name", "Asked", "-diagnostic-style", "llvm", "-suppress-warnings",
                             "-I", modules.path, "-I", modules.appendingPathComponent("Modules").path, "-Xcc", "-fmodule-map-file=\(bridge.path)"] + files.keys.sorted()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let late = DispatchWorkItem { process.terminate() }  // an expression Swift can't make out in reasonable time
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: late)
        process.waitUntilExit()
        late.cancel()
        if process.terminationStatus == 0 { return [] }
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        let errors = Self.errors(text, files)
        if errors.isEmpty, process.terminationReason == .uncaughtSignal { return ["Swift needs too long to make out this code. Write simpler expressions"] }
        guard !errors.isEmpty else { throw AskProblem("The code couldn't be checked: \(text.split(separator: "\n").first.map { String($0.prefix(200)) } ?? "Swift said nothing")") }
        return errors
    }

    // "/tmp/x/Cube.swift:4:38: error: message" with the line it is about, the first ones only: the others often follow from them
    static func errors(_ text: String, _ files: [String: String]) -> [String] {
        var out: [String] = []
        for found in text.matches(of: /(?m)^(.*?\.swift):(\d+):\d+: error: (.+)$/) {
            guard let name = files.keys.filter({ $0 == found.1 || found.1.hasSuffix("/\($0)") }).max(by: { $0.count < $1.count }), let n = Int(found.2) else { continue }
            let lines = files[name]!.components(separatedBy: "\n")
            let line = lines.indices.contains(n - 1) ? lines[n - 1].trimmingCharacters(in: .whitespaces) : ""
            let one = "\(name), line \(n): \(found.3)" + (line.isEmpty ? "" : " in `\(line)`")
            if !out.contains(one) { out.append(one) }
        }
        return Array(out.prefix(10))
    }
}
