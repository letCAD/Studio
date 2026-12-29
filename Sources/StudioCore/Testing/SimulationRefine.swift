import Foundation

// Where a mesh is too coarse for the answer, and how fine it should be there. The stress worked out inside each piece
// jumps from one piece to the next; the more it jumps, the further off it is (Zienkiewicz and Zhu's estimate). Pieces
// get smaller there only, so roundings that carry little stay coarse
struct SimulationErrors {
    var pieces: [Double]  // each piece's part of the error, as energy
    var energy: Double  // of the whole bend

    // how far off the bend is in all, 0 to 1
    static func share(_ all: [SimulationErrors]) -> Double {
        let off = all.reduce(0) { $0 + $1.pieces.reduce(0, +) }, energy = all.reduce(0) { $0 + $1.energy }
        return energy + off > 0 ? (off / (energy + off)).squareRoot() : 0
    }

    init(_ mesh: SimulationMesh, _ moves: ArraySlice<V3>, _ material: SimulationMaterial) {
        let first = moves.startIndex, nu = material.poisson
        let shear = material.stiffness / (2 * (1 + nu)), lame = material.stiffness * nu / ((1 + nu) * (1 - 2 * nu))
        let middles = [(4, 0, 1), (5, 1, 2), (6, 2, 0), (7, 0, 3), (8, 1, 3), (9, 2, 3)]
        var volumes: [Double] = [], stresses: [Stress] = []  // four for each piece, at its corners
        var sum = [Stress](repeating: .zero, count: mesh.points.count), weight = [Double](repeating: 0, count: mesh.points.count)
        volumes.reserveCapacity(mesh.elements.count)
        stresses.reserveCapacity(4 * mesh.elements.count)
        for e in mesh.elements {
            let p = (0..<4).map { mesh.points[e[$0]] }, u = e.map { moves[first + $0] }
            let six = (p[1] - p[0]).dot((p[2] - p[0]).cross(p[3] - p[0]))
            // how each corner's share changes along x, y and z
            var slope = [V3.zero, (p[2] - p[0]).cross(p[3] - p[0]) * (1 / six), (p[3] - p[0]).cross(p[1] - p[0]) * (1 / six), (p[1] - p[0]).cross(p[2] - p[0]) * (1 / six)]
            slope[0] = (slope[1] + slope[2] + slope[3]) * -1
            volumes.append(abs(six) / 6)
            for i in 0..<4 {
                var g = (V3.zero, V3.zero, V3.zero)  // how x, y and z of the movement change
                func add(_ move: V3, _ way: V3) { g.0 += way * move.x; g.1 += way * move.y; g.2 += way * move.z }
                for a in 0..<4 { add(u[a], slope[a] * (a == i ? 3 : -1)) }
                for (m, a, b) in middles where a == i || b == i { add(u[m], slope[a == i ? b : a] * 4) }
                let grows = lame * (g.0.x + g.1.y + g.2.z)
                let s = Stress(grows + 2 * shear * g.0.x, grows + 2 * shear * g.1.y, grows + 2 * shear * g.2.z, shear * (g.0.y + g.1.x), shear * (g.1.z + g.2.y), shear * (g.2.x + g.0.z), 0, 0)
                stresses.append(s)
                sum[e[i]] += s * volumes.last!
                weight[e[i]] += volumes.last!
            }
        }
        // of a stress that changes evenly over a piece, given at its corners
        func energy(_ s: [Stress], _ volume: Double) -> Double {
            func one(_ s: Stress) -> Double {
                let sum = s[0] + s[1] + s[2], squares = s[0] * s[0] + s[1] * s[1] + s[2] * s[2] + 2 * (s[3] * s[3] + s[4] * s[4] + s[5] * s[5])
                return ((1 + nu) * squares - nu * sum * sum) / material.stiffness
            }
            return (s.reduce(0) { $0 + one($1) } + one(s[0] + s[1] + s[2] + s[3])) * volume / 20
        }
        pieces = []
        pieces.reserveCapacity(mesh.elements.count)
        self.energy = 0
        for (i, e) in mesh.elements.enumerated() {
            let own = Array(stresses[4 * i..<4 * i + 4])
            pieces.append(energy((0..<4).map { sum[e[$0]] * (1 / weight[e[$0]]) - own[$0] }, volumes[i]))
            self.energy += energy(own, volumes[i])
        }
    }
    typealias Stress = SIMD8<Double>  // xx, yy, zz, xy, yz, zx
}

extension SimulationMesh {
    // about how long the sides of a piece are
    func size(_ element: Int) -> Double {
        let p = elements[element].prefix(4).map { points[$0] }
        return pow(abs((p[1] - p[0]).dot((p[2] - p[0]).cross(p[3] - p[0]))) * 2.squareRoot(), 1 / 3)
    }

    // The sizes for the next mesh of each part, by point, that spread about `count` pieces so that all of them are equally
    // far off. least and most: for each part, from its first mesh
    static func sizes(_ parts: [(mesh: SimulationMesh, errors: SimulationErrors, least: Double, most: Double)], count: Double) -> [[Double]] {
        let now = parts.map { part in part.mesh.elements.indices.map { part.mesh.size($0) } }
        func wanted(_ part: Int, _ i: Int, _ scale: Double) -> Double {
            let h = now[part][i], raw = h * scale * pow(max(parts[part].errors.pieces[i], 1e-300), -1.0 / 7)
            return min(max(raw, h / 4, parts[part].least), h * 2, parts[part].most)
        }
        func made(_ scale: Double) -> Double {
            parts.indices.reduce(0) { sum, p in now[p].indices.reduce(sum) { $0 + pow(now[p][$1] / wanted(p, $1, scale), 3) } }
        }
        var low = -60.0, high = 60.0  // of the scale, as powers of e; bigger ones give fewer pieces
        for _ in 0..<50 { let mid = (low + high) / 2; if made(exp(mid)) > count { low = mid } else { high = mid } }
        let scale = exp(high)
        return parts.indices.map { p in
            let mesh = parts[p].mesh
            var size = [Double](repeating: .infinity, count: mesh.points.count)
            for (i, e) in mesh.elements.enumerated() { let h = wanted(p, i, scale); for n in e.prefix(4) { size[n] = min(size[n], h) } }
            // no sudden steps from small to big
            for _ in 0..<12 {
                var changed = false
                for e in mesh.elements {
                    for a in 0..<4 { for b in 0..<4 where a != b {
                        let most = size[e[a]] + 0.6 * (mesh.points[e[a]] - mesh.points[e[b]]).length
                        if size[e[b]] > most * 1.0001 { size[e[b]] = most; changed = true }
                    } }
                }
                if !changed { break }
            }
            return size
        }
    }

    // those sizes, as Gmsh reads them
    func sizeView(_ sizes: [Double]) -> String {
        func short(_ v: Double) -> String { String(format: "%.6g", v) }
        var text = "View \"size\" {\n"
        text.reserveCapacity(elements.count * 150)
        let places = points.map { "\(short($0.x)),\(short($0.y)),\(short($0.z))" }, values = sizes.map(short)
        for e in elements { text += "SS(\(e.prefix(4).map { places[$0] }.joined(separator: ","))){\(e.prefix(4).map { values[$0] }.joined(separator: ","))};\n" }
        return text + "};\n"
    }

    // Whether two faces meet in a sharp inside corner at a point or beside it, where the stress has no end: the smaller
    // the pieces, the higher it gets
    func isInsideCorner(_ point: V3, within reach: Double) -> Bool {
        var sides: [[Int]: [Int]] = [:]  // the triangles on each side of a triangle
        for (i, t) in skin.enumerated() where t.prefix(3).contains(where: { (points[$0] - point).length < 4 * reach }) {
            for (a, b) in [(0, 1), (1, 2), (2, 0)] { sides[[t[a], t[b]].sorted(), default: []].append(i) }
        }
        return sides.contains { side, both in
            guard both.count == 2, faces[both[0]] != faces[both[1]] else { return false }
            let a = points[side[0]], along = points[side[1]] - a, t = max(0, min(1, (point - a).dot(along) / along.dot(along)))
            guard (a + along * t - point).length < reach else { return false }
            let first = triangle(both[0]).across.unit, second = triangle(both[1]).across.unit
            let far = skin[both[1]].prefix(3).first { !side.contains($0) }!
            return first.dot(second) < 0.85 && (points[far] - a).dot(first) > 0
        }
    }
}
