import Foundation

// The parts that can be different with other sizes, told by the instant previews of both without building anything. It
// describes each part as letCAD's tree, so one with the same tree is the same solid
public struct TouchedParts: Sendable {
    public var others: Set<String> = []  // have to be built
    public var moved: [String: Move] = [:]  // the same solid somewhere else
    public var all: [String] = []  // every part of the model, in order
    public var names: Set<String> { others.union(moved.keys) }

    public func of(_ some: Set<String>) -> TouchedParts { TouchedParts(others: others.intersection(some), moved: moved.filter { some.contains($0.key) }, all: all.filter(some.contains)) }

    // nil when that can't be told: the preview leaves a step out, or it's another set of parts
    public static func between(_ before: String, _ after: String) -> TouchedParts? {
        guard let a = Preview(before), let b = Preview(after), a.names == b.names, a.ghosts == b.ghosts, a.issues == b.issues, !a.leavesOut else { return nil }
        var touched = TouchedParts()
        touched.all = a.names
        for (a, b) in zip(a.parts, b.parts) where a.opaque || a.tree != b.tree || a.place != b.place {
            if !a.opaque, a.tree == b.tree, let move = Move(from: a.place, to: b.place) { touched.moved[a.name] = move } else { touched.others.insert(a.name) }
        }
        return touched
    }

    // from where a part was to where it is, turned and shifted
    public struct Move: Sendable, Equatable {
        let rows: [SIMD3<Double>], shift: SIMD3<Double>

        // the first three numbers of each of three rows turn, the fourth shifts. nil for a mirrored one
        init?(from: [Double], to: [Double]) {
            guard from.count == 12, to.count == 12 else { return nil }
            let turn = { (m: [Double]) in (0..<3).map { SIMD3(m[4 * $0], m[4 * $0 + 1], m[4 * $0 + 2]) } }
            let a = turn(from), b = turn(to)
            // turning back is the same numbers with rows and columns swapped
            rows = b.map { row in SIMD3((row * a[0]).sum(), (row * a[1]).sum(), (row * a[2]).sum()) }
            let (x, y, z) = (rows[0], rows[1], rows[2])
            let volume = x.x * (y.y * z.z - y.z * z.y) - x.y * (y.x * z.z - y.z * z.x) + x.z * (y.x * z.y - y.y * z.x)
            guard abs(volume - 1) < 1e-6 else { return nil }
            let old = SIMD3(from[3], from[7], from[11])
            shift = SIMD3(to[3], to[7], to[11]) - SIMD3((rows[0] * old).sum(), (rows[1] * old).sum(), (rows[2] * old).sum())
        }

        public func callAsFunction(_ p: SIMD3<Double>) -> SIMD3<Double> { SIMD3((rows[0] * p).sum(), (rows[1] * p).sum(), (rows[2] * p).sum()) + shift }

        // a mesh's corners, x, y and z of each
        public func callAsFunction(_ positions: [Float]) -> [Float] {
            var out = positions
            for i in stride(from: 0, to: positions.count - 2, by: 3) {
                let p = self(SIMD3(Double(positions[i]), Double(positions[i + 1]), Double(positions[i + 2])))
                (out[i], out[i + 1], out[i + 2]) = (Float(p.x), Float(p.y), Float(p.z))
            }
            return out
        }
    }

    private struct Preview {
        struct Part {
            let name: String
            let ghost: Bool
            let opaque: Bool  // only the box around it is known
            let tree: Data  // of the solid before it's put in its place
            let place: [Double]
        }
        let parts: [Part]
        let issues: [String]  // what it shows differently, with the size of a fillet it can't draw
        var names: [String] { parts.map(\.name) }
        var ghosts: [Bool] { parts.map(\.ghost) }
        // a thread, or a step of the model's own: its sizes are nowhere in the preview
        var leavesOut: Bool { issues.contains { $0.contains("not in the instant preview") } }

        // a solid used in several places has an id, another one in each program
        private static func unnamed(_ node: [String: Any]) -> [String: Any] {
            var node = node
            if node["op"] as? String == "once" { node["id"] = nil }
            for key in ["child", "a", "b"] { if let child = node[key] as? [String: Any] { node[key] = unnamed(child) } }
            if let children = node["children"] as? [[String: Any]] { node["children"] = children.map(unnamed) }
            return node
        }

        init?(_ text: String) {
            guard let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
                  let parts = json["parts"] as? [[String: Any]], let issues = json["issues"] as? [String] else { return nil }
            var all: [Part] = []
            for part in parts {
                guard let name = part["name"] as? String, var node = part["node"] as? [String: Any] else { return nil }
                var place: [Double] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]
                if node["op"] as? String == "place", let m = node["m"] as? [Double], let child = node["child"] as? [String: Any] { (place, node) = (m, child) }
                guard let tree = try? JSONSerialization.data(withJSONObject: Self.unnamed(node), options: .sortedKeys) else { return nil }
                all.append(Part(name: name, ghost: part["ghost"] as? Bool ?? false, opaque: part["opaque"] as? Bool ?? true, tree: tree, place: place))
            }
            guard Set(all.map(\.name)).count == all.count else { return nil }
            (self.parts, self.issues) = (all, issues)
        }
    }
}
