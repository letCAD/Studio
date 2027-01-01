// A small picture of a model as its last build left it, to tell projects apart before one is opened. Nothing is compiled
// or built for it: a project that was never built has none, unless it is one of the ReadyExamples. It's drawn once and kept in the package's .build, until the
// model is built again or its code, which has its colours, changes.

import StudioCore
import Foundation

public enum Thumbnail {
    static let width = 320, height = 240  // pixels, shown at half of that at most

    // drawn one after the other, beside the server's queue and after the builds
    private static let queue = DispatchQueue(label: "code2cad.thumbnails", qos: .utility)

    // `/thumbnail?path=…`, for a model of the tree that starts at top or a recent project; nil when there is no picture
    public static func answer(_ request: String, under top: URL?, _ done: @escaping @Sendable (Data?) -> Void) {
        let path = URLComponents(string: request)?.queryItems?.first { $0.name == "path" }?.value
        queue.async {
            guard let folder = path.map({ URL(fileURLWithPath: $0).standardizedFileURL }),
                  top.map({ isInside(folder, $0) || folder.path == $0.standardizedFileURL.path }) == true
                    || Recent.list().contains(where: { $0.standardizedFileURL.path == folder.path }) else { return done(nil) }
            done(png(of: folder))
        }
    }

    // for the Mac app, which needs no server for it
    public static func picture(of folder: URL) async -> Data? {
        await withCheckedContinuation { done in queue.async { done.resume(returning: png(of: folder)) } }
    }

    // of the model in this folder
    static func png(of folder: URL) -> Data? {
        guard let project = try? Project.locate(folder), project.folder.path == folder.standardizedFileURL.path else { return nil }
        let kept = file(of: project), builds = project.builds()
        let saved = { try? Data(contentsOf: kept) }
        guard let newest = builds.first?.date else { return saved() ?? ReadyExamples.picture(of: project).flatMap { try? Data(contentsOf: $0) } }
        let changed = ([newest] + codeDates(project)).max()!
        if let drawn = modified(kept), drawn >= changed.addingTimeInterval(-0.001), let data = saved() { return data }
        for (build, _) in builds {
            // a viewer may replace the build meanwhile; the parts isolated for a focused one are only some
            guard let data = png(of: project, builtIn: build) else { continue }
            // dated as what it was drawn from, so that a build finished meanwhile is newer
            if (try? data.write(to: kept, options: .atomic)) != nil { try? FileManager.default.setAttributes([.modificationDate: changed], ofItemAtPath: kept.path) }
            return data
        }
        return saved()
    }

    public static func png(of project: Project, builtIn folder: URL) -> Data? {
        draw(folder, project).map { PNG.data($0.pixels, width: $0.width, height: $0.height) }
    }

    static func file(of project: Project) -> URL { project.root.appendingPathComponent(".build/thumbnail-\(project.module).png") }

    private static func codeDates(_ project: Project) -> [Date] {
        let files = (try? FileManager.default.contentsOfDirectory(at: project.sources, includingPropertiesForKeys: nil)) ?? []
        return (files.filter { $0.pathExtension == "swift" } + [Config.file(in: project.folder)]).compactMap(modified)
    }

    // what it needs of a build's report.json
    private struct Report: Decodable {
        struct Part: Decodable {
            let name, file, layer: String
            let color: Int?
            let edges: String?
            let paint: PartPaint?
        }
        struct Layer: Decodable {
            let label: String
            let color: Int
            let visible: Bool
            let file, find: String?
        }
        struct View: Decodable { let direction: [Double] }
        let focus: [String]?
        let parts, references: [Part]
        let layers: [Layer]
        let views: [View]
    }
    private struct Edges: Decodable { let sharp, smooth: [[Double]] }

    private static func draw(_ build: URL, _ project: Project) -> Picture? {
        let decoder = JSONDecoder()
        guard let data = try? Data(contentsOf: build.appendingPathComponent("report.json")), let report = try? decoder.decode(Report.self, from: data),
              report.focus == nil else { return nil }
        let hidden = Set(report.layers.filter { !$0.visible }.map(\.label)), all = report.parts + report.references
        let shown = all.contains { !hidden.contains($0.layer) } ? all.filter { !hidden.contains($0.layer) } : all
        // the colours the viewer paints them in
        let marks = scanSizes(project.texts()).colors
        let colors = ColorAssignment(marks: marks, parts: all.map { (name: $0.name, json: $0.color, layer: $0.layer) },
                                     layers: report.layers.map { (label: $0.label, file: $0.file, find: $0.find) }, sizes: [],
                                     paints: Dictionary(all.compactMap { part in part.paint.map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a }))
        var solids: [Picture.Solid] = []
        for part in shown {
            guard let stl = try? Data(contentsOf: build.appendingPathComponent(part.file)), let corners = Picture.corners(stl: stl) else { return nil }
            let edges = part.edges.flatMap { try? Data(contentsOf: build.appendingPathComponent($0)) }.flatMap { try? decoder.decode(Edges.self, from: $0) }
            let color = colors.color(ofPart: part.name, json: part.color, layer: part.layer, marks: marks, layers: report.layers.map { (label: $0.label, color: $0.color) })
            solids.append(.init(corners: corners, color: color, sharp: edges?.sharp ?? [], smooth: edges?.smooth ?? []))
        }
        let from = report.views.first?.direction ?? []
        return Picture(solids, from: from.count == 3 ? SIMD3(from[0], from[1], from[2]) : SIMD3(1, -1.3, 0.8), width: width, height: height)
    }
}
