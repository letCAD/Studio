import Code2CADCore
import Foundation

// The model's code in its files. `latest` is as it was read last, everything else is read when it's asked for.
// All of it is used on the server's queue
final class ModelCode: @unchecked Sendable {
    let project: Project
    private(set) var dates: [String: Date]  // of the files in the model's folder, with code2cad.json, which can change the sizes
    private(set) var latest = SizeCode([:])

    init(_ project: Project) {
        self.project = project
        dates = Self.dates(project)
        latest = SizeCode(texts())
    }

    // whether a file changed since the last time
    func look() -> Bool {
        let now = Self.dates(project)
        guard now != dates else { return false }
        dates = now
        return true
    }

    func read() { latest = SizeCode(texts()) }

    private static func dates(_ project: Project) -> [String: Date] {
        let files = (try? FileManager.default.contentsOfDirectory(at: project.sources, includingPropertiesForKeys: nil)) ?? []
        var dates: [String: Date] = [:]
        for file in files where file.pathExtension == "swift" { dates[file.lastPathComponent] = modified(file) }
        let config = Config.file(in: project.folder)
        dates[config.lastPathComponent] = modified(config)
        return dates
    }

    // MARK: - by name, only the model's own files

    func has(_ name: String) -> Bool { dates[name] != nil }

    func text(_ name: String) -> String? {
        has(name) ? try? String(contentsOf: project.sources.appendingPathComponent(name), encoding: .utf8) : nil
    }

    var swiftTexts: [String: String] {
        var texts: [String: String] = [:]
        for name in dates.keys where name.hasSuffix(".swift") { texts[name] = text(name) }
        return texts
    }

    // with code2cad.json, wherever that is
    func texts() -> [String: String] {
        var texts = swiftTexts
        texts["code2cad.json"] = try? String(contentsOf: Config.file(in: project.folder), encoding: .utf8)
        return texts
    }

    // the same of the code an example was made from
    static func texts(of original: Project) -> [String: String] {
        var texts = original.texts()
        texts["code2cad.json"] = try? String(contentsOf: Config.file(in: original.folder), encoding: .utf8)
        return texts
    }

    func write(_ text: String, to name: String) -> Bool {
        (try? text.write(to: project.sources.appendingPathComponent(name), atomically: true, encoding: .utf8)) != nil
    }

    // MARK: - by path from the package's folder

    var folder: String { fromRoot(project.sources) }

    // every Swift file that is compiled with the model
    func swiftFiles() -> [String] {
        let inside = (try? FileManager.default.subpathsOfDirectory(atPath: project.sources.path)) ?? []
        return inside.filter { $0.hasSuffix(".swift") && !$0.hasPrefix(".") && !$0.contains("/.") }.sorted().map { "\(folder)/\($0)" }
    }

    var config: String { fromRoot(Config.file(in: project.folder)) }
    var tests: String { fromRoot(SimulationFile.file(in: project.folder)) }

    // a file whose text is the same bytes again when it's written
    func sameBytes(_ path: String) -> (path: String, text: String)? {
        guard let data = try? Data(contentsOf: project.root.appendingPathComponent(path)), let text = String(data: data, encoding: .utf8),
            Data(text.utf8) == data
        else { return nil }
        return (path, text)
    }

    // whether its target can use letCAD's Parts
    var hasParts: Bool { (try? PackageInfo.load(project.root))?.target(at: project.sources)?.products.contains("Parts") == true }

    private func fromRoot(_ file: URL) -> String {
        String(file.standardizedFileURL.path.dropFirst(project.root.standardizedFileURL.path.count + 1))
    }
}
