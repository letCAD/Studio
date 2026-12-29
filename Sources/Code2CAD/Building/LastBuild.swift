import Code2CADCore
import Foundation

// The model shown when this project was open last, by a viewer on any port, so that there is something to look at while
// it's built again
struct LastBuild {
    let project: Project
    let port: UInt16
    let previews: URL  // this viewer's builds, emptied but for the last one

    // ready: an example's shapes, until it's built here with its STEP files
    func take(ready: URL?) -> (shown: Shown, report: Report)? {
        let files = FileManager.default
        let folder = previews.appendingPathComponent("last")
        let found = find(ready)
        let kept = previews.deletingLastPathComponent().appendingPathComponent("last-\(project.module)-\(port)")
        try? files.removeItem(at: kept)
        if let found { try? files.copyItem(at: found.folder, to: kept) }  // another viewer may still show it
        try? files.removeItem(at: previews)
        guard let found, (try? files.createDirectory(at: previews, withIntermediateDirectories: true)) != nil,
            (try? files.moveItem(at: kept, to: folder)) != nil
        else { return nil }
        return (Shown(folder: folder, date: found.date), found.report)
    }

    private func find(_ ready: URL?) -> (folder: URL, report: Report, date: Date)? {
        for (folder, date) in project.viewerBuilds() {
            // the parts isolated then were only some of them
            if let report = Report.read(in: folder), report.focus == nil { return (folder, report, date) }
        }
        if let ready, let report = Report.read(in: ready) { return (ready, report, .distantPast) }
        // what was built last on another computer
        let prebuilt = Prebuilt.folder(of: project)
        return Report.read(in: prebuilt).map { (prebuilt, $0, modified(prebuilt.appendingPathComponent("report.json")) ?? .distantPast) }
    }

    // whether a file in the project's folder is newer, other than what is built or hidden
    func isOlderThanFiles(_ date: Date) -> Bool {
        let found = FileManager.default.enumerator(
            at: project.folder, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles])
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

    // what viewers of this model on other ports left, once they're closed: the last of it was taken above
    func removeOthers() {
        DispatchQueue.global(qos: .utility).async { [project, port] in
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
}
