import Foundation
import OCCTSwift
import Code2CADCore

// The solid's own edges, for the viewers to draw as thin lines over the shaded faces, as CAD apps do. They come from
// OpenCascade rather than from the triangles, so a shallow edge is drawn too and a coarse mesh adds none of its own.
struct EdgeLines: Codable {
    var sharp: [[Double]] = []  // where two faces meet at an angle, or a face ends: x, y, z of each point along the edge
    var smooth: [[Double]] = []  // where a fillet runs into its face: the viewers draw these fainter

    // `deflection` is the one the shape was meshed with: the points are then the mesh's own, so a line lies on the triangles
    init(_ shape: Shape, deflection: Double) {
        let edges = shape.edges()
        // a copy that knows how smoothly the faces meet at each edge, with the edges in the same order
        let known = shape.encodingRegularity(toleranceDegrees: 1)?.subShapes(ofType: .edge) ?? []
        for (i, edge) in edges.enumerated() {
            let continuity = known.count == edges.count ? Shape.maxContinuity(edge: known[i]) : 0
            // GeomAbs_Shape: 0 is an angle, 1 and 2 the same direction. From 3 on the curvature is the same too, so there is
            // nothing to see: the seam of a cylinder, or a flat face in two pieces
            guard continuity < 3 else { continue }
            var points = edge.meshPolygonPoints().map { SIMD3($0.0, $0.1, $0.2) }
            // not meshed, or cut off at the 1000 points it can answer
            if points.count < 2 || points.count >= 1000 {
                points = edge.tangentialDeflectionPoints(angularDeflection: 0.2, curvatureDeflection: deflection).map { SIMD3($0.x, $0.y, $0.z) }
            }
            // a side with no length, as at a cone's tip or a sphere's pole, isn't an edge anyone sees
            guard let first = points.first, points.contains(where: { (($0 - first) * ($0 - first)).sum() > 1e-12 }) else { continue }
            let line = points.flatMap { [$0.x, $0.y, $0.z] }.map { ($0 * 1e4).rounded() / 1e4 }
            if continuity == 0 { sharp.append(line) } else { smooth.append(line) }
        }
    }

    func moved(_ move: TouchedParts.Move) -> EdgeLines {
        func all(_ lines: [[Double]]) -> [[Double]] {
            lines.map { line in
                stride(from: 0, to: line.count - 2, by: 3).flatMap { i in
                    let p = move(SIMD3(line[i], line[i + 1], line[i + 2]))
                    return [p.x, p.y, p.z].map { ($0 * 1e4).rounded() / 1e4 }
                }
            }
        }
        var out = self
        (out.sharp, out.smooth) = (all(sharp), all(smooth))
        return out
    }

    // the same file for the same lines, as git may keep it, see Prebuilt
    func write(to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(self).write(to: file, options: .atomic)
    }
}
