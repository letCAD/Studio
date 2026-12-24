import Foundation

// one mesh of the part with the test's places found on it, ready for CalculiX
struct SimulationProblem {
    struct Press {
        let triangles: [Int]
        let shares: [Int: Double]
        let force: V3
        let opposite: Bool
        let index: Int  // of the test's press
        var way: V3 { force.unit }
    }
    let mesh: SimulationMesh
    let material: SimulationMaterial
    let held: [[Int]]  // triangles
    var presses: [Press] = []
    var fixed: [(point: Int, axes: ClosedRange<Int>)] = []
    var balanced: Bool { held.isEmpty }

    init(_ mesh: SimulationMesh, test: SimulationTest, material: SimulationMaterial, box: Box3) throws {
        (self.mesh, self.material) = (mesh, material)
        var unclear: [String] = []
        func find(_ place: SimulationPlace, _ name: String) -> [Int] {
            guard let found = mesh.find(place, box: box), mesh.area(found) > 0 else { unclear.append(name); return [] }
            return found
        }
        held = test.held.enumerated().map { find($1, "held \($0)") }
        let found = test.presses.enumerated().map { i, press in (find(press.at, "press \(i)"), press.opposite.map { find($0, "opposite \(i)") }) }
        if !unclear.isEmpty { throw SimulationError("Some places can't be found on the part as it is now. Pick them again", unclear: unclear) }
        guard !test.presses.isEmpty else { throw SimulationError("Nothing presses on the part. Add a press or a pinch") }

        for (i, press) in test.presses.enumerated() {
            guard press.force.isFinite, press.force > 0 else { throw SimulationError("A force has to be more than 0 N") }
            let (here, there) = found[i], shares = mesh.shares(here)
            if let there {  // along the line between the two, so that they balance each other
                let others = mesh.shares(there), line = middle(others) - middle(shares)
                guard line.length > 0.01 else { throw SimulationError("The two sides of a pinch are in the same place") }
                presses.append(Press(triangles: here, shares: shares, force: line.unit * press.force, opposite: false, index: i))
                presses.append(Press(triangles: there, shares: others, force: line.unit * -press.force, opposite: true, index: i))
            } else {
                var way = V3.zero
                if let given = press.direction, given.count == 3, V3(given).length > 0 { way = V3(given).unit } else {
                    for t in here { way += mesh.triangle(t).across }
                    guard way.length > 1e-9 else { throw SimulationError("A face that goes all the way round has no direction of its own. Choose one for the press") }
                    way = -way.unit
                }
                presses.append(Press(triangles: here, shares: shares, force: way * press.force, opposite: false, index: i))
            }
        }

        if !held.isEmpty {
            fixed = Set(held.flatMap { $0.flatMap { mesh.skin[$0] } }).sorted().map { ($0, 1...3) }
        } else {
            // nothing holds it, so the presses have to balance. Three points then only keep it from drifting, and carry no force
            var force = V3.zero, turn = V3.zero, all = 0.0
            for p in presses {
                all += p.force.length
                force += p.force
                turn += middle(p.shares).cross(p.force)
            }
            guard force.length < 0.001 * all, turn.length < 0.001 * all * box.size.length else {
                throw SimulationError("Nothing holds the part, so it would fly off. Hold a face, or press from both sides")
            }
            fixed = Self.threePoints(mesh)
        }
    }

    func middle(_ shares: [Int: Double]) -> V3 { shares.reduce(V3.zero) { $0 + mesh.points[$1.key] * $1.value } }

    // a point held in x, y and z, one far along x held in the other two, and one off to the side held in the last: turned
    // round so that the axes are the ones that stop each turn
    private static func threePoints(_ mesh: SimulationMesh) -> [(point: Int, axes: ClosedRange<Int>)] {
        let corners = Set(mesh.skin.flatMap { $0.prefix(3) }).sorted()
        let p = mesh.points
        let a = corners.min { p[$0].x < p[$1].x }!
        // far from a along x, and near it in y and z
        let b = corners.max { p[$0].x - (abs(p[$0].y - p[a].y) + abs(p[$0].z - p[a].z)) < p[$1].x - (abs(p[$1].y - p[a].y) + abs(p[$1].z - p[a].z)) }!
        // far from the line through a along y
        let c = corners.max { abs(p[$0].y - p[a].y) < abs(p[$1].y - p[a].y) }!
        return [(a, 1...3), (b, 2...3), (c, 3...3)]
    }

    // CalculiX's input. Its numbers start at 1
    func input() -> String {
        func short(_ v: Double) -> String { String(format: "%.10g", v) }  // it takes no more than 20 characters
        var text = "*NODE,NSET=ALL\n"
        let used = Set(mesh.elements.joined()).sorted()
        text.reserveCapacity(used.count * 60 + mesh.elements.count * 80)
        for n in used { let p = mesh.points[n]; text += "\(n + 1),\(short(p.x)),\(short(p.y)),\(short(p.z))\n" }
        text += "*ELEMENT,TYPE=C3D10,ELSET=PART\n"
        for (i, e) in mesh.elements.enumerated() { text += "\(i + 1),\(e.map { String($0 + 1) }.joined(separator: ","))\n" }
        text += "*MATERIAL,NAME=M\n*ELASTIC\n\(material.stiffness),\(material.poisson)\n*SOLID SECTION,ELSET=PART,MATERIAL=M\n"
        return text + end(loads)
    }

    // N on each point
    var loads: [Int: V3] {
        var loads: [Int: V3] = [:]
        for p in presses { for (n, share) in p.shares { loads[n, default: .zero] += p.force * share } }
        return loads
    }

    // what holds and presses, and what is asked of CalculiX
    func end(_ loads: [Int: V3]) -> String {
        func short(_ v: Double) -> String { String(format: "%.10g", v) }
        var text = "*BOUNDARY\n"
        for f in fixed { text += "\(f.point + 1),\(f.axes.lowerBound),\(f.axes.upperBound)\n" }
        text += "*STEP\n*STATIC\n*CLOAD\n"
        for (n, f) in loads.sorted(by: { $0.key < $1.key }) {
            for (axis, value) in f.array.enumerated() where value != 0 { text += "\(n + 1),\(axis + 1),\(short(value))\n" }
        }
        return text + "*NODE FILE\nU\n*EL FILE\nS\n*END STEP\n"
    }

    // how far each point moves and its von Mises stress, from CalculiX's .frd file
    static func read(_ data: Data, points: Int) throws -> (moves: [V3], stress: [Double]) {
        var moves = [V3](repeating: .zero, count: points), stress = [Double](repeating: 0, count: points)
        var reader = TextReader(data), block = "", seen = Set<String>()
        while !reader.atEnd {
            let line = reader.line()
            guard line.count > 3, reader.bytes[line.lowerBound + 1] == 0x2d else { continue }  // " -1", " -3" or " -4"
            switch reader.bytes[line.lowerBound + 2] {
            case 0x34:
                block = String(reader.text(line).dropFirst(3).split(separator: " ").first ?? "")
                seen.insert(block)
            case 0x33: block = ""
            case 0x31 where block == "DISP" || block == "STRESS":
                let s = line.lowerBound, n = Int(reader.number(s + 3..<s + 13)) - 1
                guard moves.indices.contains(n) else { continue }
                func v(_ i: Int) -> Double { reader.number(s + 13 + 12 * i..<s + 25 + 12 * i) }
                if block == "DISP" { moves[n] = V3(v(0), v(1), v(2)) } else {
                    let (x, y, z, xy, yz, zx) = (v(0), v(1), v(2), v(3), v(4), v(5))
                    stress[n] = (0.5 * ((x - y) * (x - y) + (y - z) * (y - z) + (z - x) * (z - x)) + 3 * (xy * xy + yz * yz + zx * zx)).squareRoot()
                }
            default: break
            }
        }
        guard seen.isSuperset(of: ["DISP", "STRESS"]), moves.allSatisfy({ $0.length.isFinite }), stress.allSatisfy(\.isFinite) else { throw SimulationError("CalculiX gave no result") }
        return (moves, stress)
    }

    func read(_ data: Data) throws -> (moves: [V3], stress: [Double]) { try Self.read(data, points: mesh.points.count) }

    // a part that nothing holds also shifts and turns a little as a whole; only the change of shape is wanted.
    // The parts that hold it, whose points come after its own, go along
    func withoutDrift(_ moves: [V3], places: [V3]? = nil) -> [V3] {
        let places = places ?? mesh.points
        let used = Set(mesh.elements.joined()), k = 1 / Double(used.count)
        var center = V3.zero, mean = V3.zero
        for n in used { center += mesh.points[n] * k; mean += moves[n] * k }
        var m = [[Double]](repeating: [0, 0, 0], count: 3), turn = V3.zero
        for n in used {
            let r = mesh.points[n] - center, a = r.array
            turn += r.cross(moves[n] - mean)
            for i in 0..<3 { for j in 0..<3 { m[i][j] += (i == j ? r.dot(r) : 0) - a[i] * a[j] } }
        }
        let (a, b, c) = (V3(m[0]), V3(m[1]), V3(m[2])), det = a.dot(b.cross(c))
        guard abs(det) > 1e-9 else { return moves }
        let w = (b.cross(c) * turn.x + c.cross(a) * turn.y + a.cross(b) * turn.z) * (1 / det)
        return moves.indices.map { moves[$0] - mean - w.cross(places[$0] - center) }
    }
}

// the part's surface with what was found, for the viewer
extension SimulationProblem {
    func result(_ solved: (moves: [V3], stress: [Double]), test: SimulationTest, others: [String: [Triangle]] = [:], room alone: SimulationResult.Room? = nil) -> SimulationResult {
        let moves = balanced ? withoutDrift(solved.moves) : solved.moves, stress = solved.stress
        var result = SimulationResult()
        result.elements = mesh.elements.count
        let order = mesh.order
        (result.points, result.triangles, result.moves, result.stress) = mesh.drawn(moves, stress)

        func spot(_ n: Int, _ value: Double) -> SimulationResult.Spot { .init(value: value, point: mesh.points[n].array) }
        func found(_ triangles: [Int], along way: V3?) -> SimulationResult.Found {
            let shares = mesh.shares(triangles)
            var moved = 0.0
            for (n, share) in shares {
                let distance: Double = way.map { moves[n].dot($0) } ?? moves[n].length
                moved += distance * share
            }
            return .init(point: middle(shares).array, area: mesh.area(triangles), moved: moved, triangles: triangles.flatMap { [$0 * 4, $0 * 4 + 1, $0 * 4 + 2, $0 * 4 + 3] })
        }
        let furthest = order.max { moves[$0].length < moves[$1].length }!
        result.most = spot(furthest, moves[furthest].length)
        result.held = held.map { found($0, along: nil) }
        result.opposites = test.presses.map { _ in nil }
        for p in presses {
            let f = found(p.triangles, along: p.way)
            if p.opposite { result.opposites[p.index] = f } else { result.presses.append(f) }
        }
        result.squeeze = zip(result.presses, result.opposites).compactMap { a, b in b.map { a.moved + $0.moved } }.max()

        // right where it's held or pressed, the stress only depends on how fine the mesh is
        let places = held + presses.map(\.triangles)
        let near = Set(places.flatMap { $0.flatMap { mesh.skin[$0] } })
        let edge = max(1, 0.01 * Box3(mesh.points).size.length)
        let rims = places.flatMap { rim(of: $0) }
        let away = order.filter { n in !near.contains(n) && !rims.contains { (mesh.points[$0] - mesh.points[n]).length < edge } }
        if let worst = away.max(by: { stress[$0] < stress[$1] }) { result.worst = spot(worst, stress[worst]) }

        result.room = alone
        if let name = test.clear, let other = others[name] { result.room = room(to: name, other, order, moves) }
        var rules: [Bool] = []
        if let limit = test.limit { rules.append(moves[furthest].length <= limit) }
        if let room = result.room { rules.append((room.left ?? 1) > 0) }
        let broken = material.strength.map { (result.worst?.value ?? 0) > $0 } ?? false
        // a part that breaks moves further than worked out, so it can fail but not pass
        if !rules.isEmpty { result.passed = rules.contains(false) ? false : broken ? nil : true }
        if broken {
            result.notes.append("The stress is over the \(Int(material.strength ?? 0)) MPa this material takes, so the part would crack or stay bent, and give more than shown")
        }
        let thick = Self.thickness(volume: mesh.elements.reduce(0.0) { sum, e in
            let p = e.prefix(4).map { mesh.points[$0] }
            return sum + abs((p[1] - p[0]).dot((p[2] - p[0]).cross(p[3] - p[0]))) / 6
        }, area: mesh.area(Array(mesh.skin.indices)))
        if moves[furthest].length > thick / 2 { result.notes.append("It moves more than half its wall, where this calculation gets less exact") }
        return result
    }

    // the points on the edge of a patch of triangles
    private func rim(of triangles: [Int]) -> [Int] {
        var count: [[Int]: [Int]] = [:]
        for t in triangles {
            let n = mesh.skin[t]
            for (i, j, middle) in [(0, 1, 3), (1, 2, 4), (2, 0, 5)] {
                let key = [n[i], n[j]].sorted()
                if count.removeValue(forKey: key) == nil { count[key] = [n[i], n[j], n[middle]] }
            }
        }
        return Array(Set(count.values.joined()))
    }

    // from each point, how far the other part is the way it moves, less how far it moves
    private func room(to name: String, _ other: [Triangle], _ order: [Int], _ moves: [V3]) -> SimulationResult.Room {
        let most = order.map { moves[$0].length }.max() ?? 0
        var best: (left: Double, point: V3)?
        let boxes = other.map { Box3([$0.a, $0.b, $0.c]) }
        for n in order where moves[n].length > most * 0.05 {
            let p = mesh.points[n], length = moves[n].length, way = moves[n] * (1 / length)
            let reach = length + (best?.left ?? 50)  // further than this can't be less room
            let ray = Box3([p, p + way * reach])
            for (t, box) in zip(other, boxes) where box.low.x <= ray.high.x && box.high.x >= ray.low.x && box.low.y <= ray.high.y && box.high.y >= ray.low.y && box.low.z <= ray.high.z && box.high.z >= ray.low.z {
                if let d = t.hit(from: p, along: way), d - length < best?.left ?? 50 { best = (d - length, p) }
            }
        }
        return .init(part: name, left: best?.left, point: best?.point.array)
    }

    static func thickness(volume: Double, area: Double) -> Double { area > 0 ? 2 * volume / area : 0 }
}
