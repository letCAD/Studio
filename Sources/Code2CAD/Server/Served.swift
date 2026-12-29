import Foundation

// which file a request's path is for, and its type; nil for anything outside the three folders. /out/ and /preview/ are the
// model's, so the page can't have folders of those names
enum Served {
    // where the page loads a build's files from
    static func address(of shown: Shown) -> String { shown.isExport ? "/out/" : address(of: shown.folder) }
    static func address(of preview: URL) -> String { "/preview/\(preview.lastPathComponent)/" }

    private static let types = [
        "html": "text/html", "js": "text/javascript", "css": "text/css", "stl": "model/stl", "step": "model/step", "3mf": "model/3mf",
        "json": "application/json",
    ]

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
