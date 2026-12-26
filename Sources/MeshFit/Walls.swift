// How thin a part's walls are, as letCAD's `walls(of:thinnerThan:)` finds them, which is slow in a project's debug build:
// rays go straight in from points all over the surface, and the wall is as thick as they go before they come out

public struct WallPlace: Sendable {
    public let thickness: Double
    public let points: (Point, Point)  // where the ray went in, and where it came out
}

extension PartMesh {
    // the thinnest place, nil when no ray came out, and those thinner than `limit`, thinnest first and a few mm apart
    public func walls(thinnerThan limit: Double) -> (thinnest: WallPlace?, thin: [WallPlace]) {
        let normals = triangles.map { cross($0.b - $0.a, $0.c - $0.a) }  // twice as long as the triangle is large
        let areas = normals.map { dot($0, $0).squareRoot() / 2 }
        let cell = max(limit / 2, (areas.reduce(0, +) / 40_000).squareRoot(), 1e-3)
        var thick: WallPlace?  // the thinnest of those that are thick enough
        var found: [(place: WallPlace, area: Double)] = []  // with the share of the surface its point stands for
        for (i, t) in triangles.enumerated() where areas[i] > 1e-12 {
            let inward = -normals[i] / (2 * areas[i])
            // the triangle cut into m × m smaller ones, a point in the middle of each
            let m = max(1, min(64, Int((areas[i].squareRoot() * 1.5 / cell).rounded(.up))))
            for u in 0..<m {
                for v in 0..<(m - u) {
                    for shift in u + v < m - 1 ? [1.0 / 3, 2.0 / 3] : [1.0 / 3] {
                        let along = (Double(u) + shift) / Double(m), across = (Double(v) + shift) / Double(m)
                        let p = t.a + along * (t.b - t.a) + across * (t.c - t.a)
                        // out through a side at a steep angle, near a corner, says nothing
                        guard let hit = hit(from: p, along: inward, except: i), dot(normals[hit.triangle], inward) > areas[hit.triangle] else { continue }
                        let place = WallPlace(thickness: hit.distance, points: (p, p + hit.distance * inward))
                        if hit.distance < limit { found.append((place, areas[i] / Double(m * m))) } else if hit.distance < thick?.thickness ?? .infinity { thick = place }
                    }
                }
            }
        }
        // thin over a sliver only is the tip of a wedge, such as where two strokes of an engraved letter meet
        let reach = max(2, limit * 2), least = max(2, 4 * limit * limit)  // mm² within reach, both sides of the wall counted
        func cube(_ p: Point) -> SIMD3<Int> { SIMD3(Int((p.x / reach).rounded(.down)), Int((p.y / reach).rounded(.down)), Int((p.z / reach).rounded(.down))) }
        let near = Dictionary(grouping: found) { cube($0.place.points.0) }
        func isWall(_ p: Point) -> Bool {
            let at = cube(p)
            var area = 0.0
            for n in 0..<27 {
                for other in near[at &+ SIMD3(n % 3 - 1, n / 3 % 3 - 1, n / 9 - 1)] ?? [] {
                    let apart = other.place.points.0 - p
                    if dot(apart, apart) < reach * reach { area += other.area }
                    if area >= least { return true }
                }
            }
            return false
        }
        let apart = max(3, limit * 3)
        var thin: [WallPlace] = []
        for (place, _) in found.sorted(by: { $0.place.thickness < $1.place.thickness }) {
            if thin.count == 8 { break }
            let p = place.points.0
            if !thin.contains(where: { dot($0.points.0 - p, $0.points.0 - p) < apart * apart }), isWall(p) { thin.append(place) }
        }
        return (thin.first ?? thick, thin)
    }

    // the first triangle a line from p goes through, and how far along; `along` is 1 mm long
    private func hit(from p: Point, along: Point, except skipped: Int) -> (triangle: Int, distance: Double)? {
        let inverse = 1 / along
        var best: (triangle: Int, distance: Double)?
        func search(_ i: Int) {
            let node = nodes[i]
            guard let enters = node.box.enters(from: p, inverse: inverse), enters < best?.distance ?? .infinity else { return }
            if node.left < 0 {
                for n in node.from..<node.to where n != skipped {
                    if let t = triangles[n].crossing(p, p + along, endless: true), t > 1e-7, t < best?.distance ?? .infinity { best = (n, t) }
                }
                return
            }
            let leftFirst = nodes[node.left].box.enters(from: p, inverse: inverse) ?? .infinity <= nodes[node.right].box.enters(from: p, inverse: inverse) ?? .infinity
            search(leftFirst ? node.left : node.right)
            search(leftFirst ? node.right : node.left)
        }
        search(0)
        return best
    }
}
