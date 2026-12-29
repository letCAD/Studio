import Foundation

extension Project {
    // The folders the viewers built this model into, on any port, the newest first; `out`, which only `letcad build`
    // writes, isn't one of them. Each has a report.json, which is written last, so the others in it are whole
    public func viewerBuilds() -> [(folder: URL, date: Date)] {
        let build = root.appendingPathComponent(".build")
        func inside(_ folder: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
        let viewers: [URL] = inside(build).filter { $0.lastPathComponent.wholeMatch(of: /preview-(.+)-\d+/)?.1 == module[...] }
        let builds: [URL] = viewers.flatMap(inside).filter { $0.lastPathComponent.contains(/^(last|\d+-(draft|exact|check))$/) }
        return builds.compactMap { folder in reportDate(folder).map { (folder, $0) } }.sorted { $0.1 > $1.1 }
    }

    // the ports viewers of this model were on, and are or left something
    public func viewerPorts() -> [UInt16] {
        let build = root.appendingPathComponent(".build")
        return ((try? FileManager.default.contentsOfDirectory(atPath: build.path)) ?? []).compactMap { name in
            guard let found = name.wholeMatch(of: /preview-(.+)-(\d+)/), found.1 == module[...] else { return nil }
            return UInt16(found.2)
        }.sorted()
    }

    // The copy that shows a part after each of its steps. It stays when the viewer is closed, as its first compile takes long
    public func stepsFolder(on port: UInt16) -> URL { root.appendingPathComponent(".build/steps-\(module)-\(port)") }

    // what the viewer on this port kept: its builds, and its copies of the programs
    public func removeViewer(on port: UInt16) {
        let build = root.appendingPathComponent(".build"), programs = runner.deletingLastPathComponent()
        for file in ["preview-\(module)-\(port)", "last-\(module)-\(port)"].map(build.appendingPathComponent)
            + [stepsFolder(on: port)] + ["\(runnerName)-builder-\(port)", "\(liveName)-\(port)"].map(programs.appendingPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    // the same with `out`, and what another computer built
    public func builds() -> [(folder: URL, date: Date)] {
        let others = [folder.appendingPathComponent("out"), Prebuilt.folder(of: self)]
        return (viewerBuilds() + others.compactMap { folder in reportDate(folder).map { (folder, $0) } }).sorted { $0.1 > $1.1 }
    }

    private func reportDate(_ folder: URL) -> Date? { modified(folder.appendingPathComponent("report.json")) }
}

public func modified(_ file: URL) -> Date? { try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date }
