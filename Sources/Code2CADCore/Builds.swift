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

    // the same with `out`
    public func builds() -> [(folder: URL, date: Date)] {
        let out = folder.appendingPathComponent("out")
        return (viewerBuilds() + (reportDate(out).map { [(out, $0)] } ?? [])).sorted { $0.1 > $1.1 }
    }

    private func reportDate(_ folder: URL) -> Date? { modified(folder.appendingPathComponent("report.json")) }
}

public func modified(_ file: URL) -> Date? { try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date }
