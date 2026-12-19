import Code2CADCore
import Foundation
import OCCTSwift

// The generated runner: `build <folder> [--params file] [--draft] [--defaults file]`, `view [port]` or `sketch`, in the project folder
public func run<D: Design>(_ design: D.Type, project: String, folder: String, sources: String, module: String, code2cad: String) -> Never {
    let launched = Date()
    var arguments = Array(CommandLine.arguments.dropFirst())
    func take(_ flag: String) -> Bool {
        guard let i = arguments.firstIndex(of: flag) else { return false }
        arguments.remove(at: i)
        return true
    }
    func value(_ flag: String) -> URL? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        defer { arguments.removeSubrange(i...i + 1) }
        return URL(fileURLWithPath: arguments[i + 1])
    }

    do {
        let draft = take("--draft")
        let file = value("--params")
        let defaults = value("--defaults")  // sizes in newer code than this program
        let only = try value("--only").map { Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: $0))) }
        let open = !take("--no-open")
        let root = URL(fileURLWithPath: project)
        let place = Project(root: root, folder: URL(fileURLWithPath: folder), sources: URL(fileURLWithPath: sources), module: module)
        switch arguments.first {
        case "view":
            try Server<D>(project: place, code2cad: URL(fileURLWithPath: code2cad), open: open, port: arguments.dropFirst().first.flatMap(UInt16.init) ?? 8787).run()
        case "build":
            Messenger.setDefaultTraceLevel(.warning)
            let out = URL(fileURLWithPath: arguments.dropFirst().first ?? "out")
            let standard = try defaults.map { try D(overrides: $0, checked: false) } ?? D()
            let model = try file.map { try D(overrides: $0, on: standard) } ?? standard
            let report = try build(model, standard: standard, config: try Config.load(place.folder), into: out, draft: draft, only: only, launched: launched)
            for part in report.parts { print("\(part.name): \(mm(part.volume)) cm3") }
            for line in report.info { print(line) }
            for note in report.notes { print("note: \(note)") }
            print(report.problems.isEmpty ? (draft ? "draft built, not checked" : "all checks passed") : "PROBLEMS: " + report.problems.joined(separator: "; "))
            exit(report.problems.isEmpty ? 0 : 1)
        case "sketch":
            sketch(design)
        default:
            print("usage: build <folder> [--params file] [--draft] | view [port] [--no-open] | sketch")
            exit(2)
        }
    } catch {
        print("FAILED: \(error)")
        exit(1)
    }
}

// The instant preview, kept running by the viewer's server: a line of sizes in, a line of preview out.
// It only describes the model, OpenCascade makes nothing, so an answer takes a millisecond.
// Answers start with SKETCH and a tab, anything else the model prints is not one.
private struct SketchRequest: Decodable {
    let values: [String: Double]
    let defaults: [String: Double]?  // sizes in newer code than this program
}

private func sketch<D: Design>(_ design: D.Type) -> Never {
    Messenger.setDefaultTraceLevel(.warning)
    func answer(_ json: String) {
        print("SKETCH\t" + json)
        fflush(stdout)
    }
    while let line = readLine() {
        do {
            let request = try JSONDecoder().decode(SketchRequest.self, from: Data(line.utf8))
            let standard = try D(values: request.defaults ?? [:], checked: false)
            let model = try D(values: request.values, on: standard)
            answer(model.preview() ?? #"{"none":true}"#)
        } catch {
            let text = String(decoding: (try? JSONEncoder().encode(["error": "\(error)"])) ?? Data(), as: UTF8.self)
            answer(text)
        }
    }
    exit(0)
}
