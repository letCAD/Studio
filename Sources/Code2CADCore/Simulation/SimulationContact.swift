import Foundation

// Parts that push on each other. Each has a mesh of its own, and where they come near, a link goes from a point of one
// to the triangle of the other across from it. CalculiX only knows linear springs here: a loose link is a stiff one while the two are pushed
// together and none when they aren't, which is worked out by solving again until no link changes. A glued one holds always

// triangles by where they are, to find near ones without going through all
struct TriangleGrid {
    let triangles: [Triangle]
    private let low: V3, cell: Double
    private var bins: [SIMD3<Int32>: [Int32]] = [:]

    init(_ triangles: [Triangle]) {
        self.triangles = triangles
        let boxes = triangles.map { Box3([$0.a, $0.b, $0.c]) }
        let all = Box3(triangles.flatMap { [$0.a, $0.b, $0.c] })
        low = triangles.isEmpty ? .zero : all.low
        cell = max(0.5, triangles.isEmpty ? 0 : all.size.length / 80, boxes.reduce(0) { $0 + $1.size.length } / Double(max(1, boxes.count)))
        for (i, box) in boxes.enumerated() { each(box) { bins[$0, default: []].append(Int32(i)) } }
    }

    private func each(_ box: Box3, _ body: (SIMD3<Int32>) -> Void) {
        func at(_ p: V3) -> SIMD3<Int32> { SIMD3(Int32(((p.x - low.x) / cell).rounded(.down)), Int32(((p.y - low.y) / cell).rounded(.down)), Int32(((p.z - low.z) / cell).rounded(.down))) }
        let a = at(box.low), b = at(box.high)
        for x in a.x...b.x { for y in a.y...b.y { for z in a.z...b.z { body(SIMD3(x, y, z)) } } }
    }

    // the first triangle met that faces the ray
    func hit(from p: V3, along d: V3, within length: Double) -> (distance: Double, triangle: Int)? {
        var best: (distance: Double, triangle: Int)?, seen = Set<Int32>()
        each(Box3([p, p + d * length])) { bin in
            for i in bins[bin] ?? [] where seen.insert(i).inserted {
                let t = triangles[Int(i)]
                guard t.across.unit.dot(d) < -0.3, let far = t.hit(from: p, along: d), far <= min(length, best?.distance ?? length) else { continue }
                best = (far, Int(i))
            }
        }
        return best
    }

    func nearest(_ p: V3, within reach: Double) -> V3? {
        var best: (distance: Double, point: V3)?, seen = Set<Int32>()
        each(Box3([p - V3(reach, reach, reach), p + V3(reach, reach, reach)])) { bin in
            for i in bins[bin] ?? [] where seen.insert(i).inserted {
                let q = triangles[Int(i)].nearest(p), far = (q - p).length
                if far <= min(reach, best?.distance ?? reach) { best = (far, q) }
            }
        }
        return best?.point
    }
}

// a part in a test: the one tested, or one that may hold it up
struct SimulationBody {
    let name: String
    let mesh: SimulationMesh
    let material: SimulationMaterial
    let shape: TriangleGrid  // the part itself, rounder than the mesh, which measures the room between two
    var glued = false  // to all it touches
    var size = 0.0  // of the pieces of its first mesh, mm
    var start = 0  // the number of its first point among all bodies'
}

struct SimulationLink {
    let point: Int  // among all bodies' points
    let others: [(point: Int, share: Double)]  // of the triangle across from it
    let way: V3  // from the first body into the second
    let gap: Double  // mm between them before the load
    let stiffness: Double  // N/mm
    let glued: Bool
    let first, second: Int  // the bodies

    func apart(_ moves: [V3]) -> V3 { others.reduce(moves[point]) { $0 - moves[$1.point] * $1.share } }
    // how far the first is into the second; below 0 there is room left
    func depth(_ moves: [V3]) -> Double { apart(moves).dot(way) - gap }
    // on the second body
    func push(_ moves: [V3]) -> V3 { glued ? apart(moves) * stiffness : way * (stiffness * depth(moves)) }
}

struct SimulationGroup {
    let main: SimulationProblem
    private(set) var bodies: [SimulationBody]  // the tested part first
    private(set) var links: [SimulationLink] = []
    private(set) var overlap: [String: Double] = [:]  // mm that parts are drawn into each other
    let size: Double  // of the mesh, mm
    var count: Int { bodies.last.map { $0.start + $0.mesh.points.count } ?? 0 }

    static let film = 0.2  // mm: as far as glue reaches
    private static let back = 0.5  // mm that parts may be drawn into each other and still be found

    init(_ main: SimulationProblem, _ body: SimulationBody, size: Double) {
        (self.main, bodies, self.size) = (main, [body], size)
        bodies[0].size = size
    }

    // links it to the bodies that are here already
    mutating func add(_ body: SimulationBody, reach: Double) {
        var body = body
        body.start = count
        bodies.append(body)
        for i in 0..<bodies.count - 1 { link(i, bodies.count - 1, reach: reach) }
    }

    mutating func remove(_ name: String) {
        let kept = bodies.dropFirst().filter { $0.name != name }, reach = links.map(\.gap).max() ?? 1
        (bodies, links, overlap) = ([bodies[0]], [], [:])
        for body in kept { add(body, reach: reach) }
    }

    private mutating func link(_ a: Int, _ b: Int, reach: Double) {
        let (first, second) = (bodies[a], bodies[b]), glued = first.glued || second.glued, mesh = first.mesh
        let grid = TriangleGrid(second.mesh.skin.indices.map(second.mesh.triangle)), near = Box3(second.mesh.points)
        let reach = max(reach, Self.film), hard = (glued ? 100 : 10) * min(first.material.stiffness, second.material.stiffness) / size
        var deepest = 0.0
        for (n, normal, area) in Self.sides(mesh) {
            let p = mesh.points[n], far = reach + Self.back
            guard p.x > near.low.x - far, p.x < near.high.x + far, p.y > near.low.y - far, p.y < near.high.y + far, p.z > near.low.z - far, p.z < near.high.z + far,
                  let met = grid.hit(from: p - normal * Self.back, along: normal, within: far) else { continue }
            // the room is measured on the parts themselves: the mesh's flat sides cut the corner on round ones
            let from = first.shape.nearest(p, within: Self.back) ?? p
            let real = second.shape.hit(from: from - normal * Self.back, along: normal, within: far + Self.back)
            let gap = (real ?? met).distance - Self.back
            guard gap <= (glued ? Self.film : reach) else { continue }
            deepest = max(deepest, -gap)
            let facing = real.map { second.shape.triangles[$0.triangle] } ?? grid.triangles[met.triangle]
            let way = glued ? normal : (normal - facing.across.unit).unit
            let at = p + normal * (met.distance - Self.back), corners = second.mesh.skin[met.triangle]
            links.append(SimulationLink(point: first.start + n, others: Self.shares(of: at, in: grid.triangles[met.triangle]).enumerated().compactMap { abs($1) > 1e-9 ? (second.start + corners[$0], $1) : nil },
                                        way: way, gap: glued ? 0 : max(0, gap), stiffness: Self.step(hard * area), glued: glued, first: a, second: b))
        }
        if deepest > 0.1 { overlap[second.name] = max(overlap[second.name] ?? 0, deepest) }
    }

    // The points that push: a triangle with 6 points carries an even pressure in its middles alone. Each with the way it
    // faces and its share of the surface; on a sharp edge, one for each side of it
    private static func sides(_ mesh: SimulationMesh) -> [(point: Int, normal: V3, area: Double)] {
        var found: [Int: [V3]] = [:]
        for i in mesh.skin.indices {
            let across = mesh.triangle(i).across
            for n in mesh.skin[i].suffix(3) where across.length > 1e-12 {
                if let same = found[n]?.firstIndex(where: { $0.unit.dot(across.unit) > 0.7 }) { found[n]![same] += across } else { found[n, default: []].append(across) }
            }
        }
        return found.sorted { $0.key < $1.key }.flatMap { n, ways in ways.map { (n, $0.unit, $0.length / 6) } }
    }

    // CalculiX takes a stiffness for a set of springs, not for each, so they are rounded to steps of a fifth
    private static func step(_ k: Double) -> Double { pow(1.2, (log(k) / log(1.2)).rounded()) }

    // how much each of a triangle's 6 points counts at a point on it
    static func shares(of p: V3, in t: Triangle) -> [Double] {
        let n = t.across, all = n.dot(n)
        let a = (t.c - t.b).cross(p - t.b).dot(n) / all, b = (t.a - t.c).cross(p - t.c).dot(n) / all, c = 1 - a - b
        return [a * (2 * a - 1), b * (2 * b - 1), c * (2 * c - 1), 4 * a * b, 4 * b * c, 4 * c * a]
    }

    // The links that push, taken from the nearest ones of another mesh of the same parts
    func closed(like other: SimulationGroup, _ pushing: [Bool]) -> [Bool] {
        func ends(_ group: SimulationGroup, _ link: SimulationLink) -> [String] { [group.bodies[link.first].name, group.bodies[link.second].name] }
        func place(_ group: SimulationGroup, _ link: SimulationLink) -> V3 { let body = group.bodies[link.first]; return body.mesh.points[link.point - body.start] }
        let before = Dictionary(grouping: other.links.indices.map { (ends: ends(other, other.links[$0]), at: place(other, other.links[$0]), way: other.links[$0].way, pushes: pushing[$0]) }, by: \.ends)
        return links.map { link in
            if link.glued { return true }
            let at = place(self, link)
            var best = Double.infinity, pushes = false
            for old in before[ends(self, link)] ?? [] where old.way.dot(link.way) > 0.5 {
                let d = old.at - at, far = d.dot(d)
                if far < best { (best, pushes) = (far, old.pushes) }
            }
            return pushes
        }
    }

    // all force that presses on the tested part, N
    var load: Double { main.presses.reduce(0) { $0 + $1.force.length } }

    // A part that only leans on others could drift, so weak springs hold it, giving 1% of the load for each mm
    private func anchors(_ body: SimulationBody) -> [Int] {
        let corners = Set(body.mesh.skin.flatMap { $0.prefix(3) }).sorted(), p = body.mesh.points
        let axes: [KeyPath<V3, Double>] = [\.x, \.y, \.z]
        return axes.flatMap { axis -> [Int] in
            let ends = [corners.min { p[$0][keyPath: axis] < p[$1][keyPath: axis] }!, corners.max { p[$0][keyPath: axis] < p[$1][keyPath: axis] }!]
            return ends.map { body.start + $0 }
        }
    }
    private var weak: Double { load * 0.01 / 6 }
    // N that these springs take, which nothing else would
    func adrift(_ body: Int, _ moves: [V3]) -> Double { (anchors(bodies[body]).reduce(V3.zero) { $0 + moves[$1] } * weak).length }

    func input(closed: [Bool]) -> String {
        guard bodies.count > 1 else { return main.input() }
        func short(_ v: Double) -> String { String(format: "%.10g", v) }
        var text = "*NODE,NSET=ALL\n", place = "*NODE\n", ties = "", rigid = "", sections = ""
        var number = 0
        for (i, body) in bodies.enumerated() {
            for n in Set(body.mesh.elements.joined()).sorted() { let p = body.mesh.points[n]; text += "\(body.start + n + 1),\(short(p.x)),\(short(p.y)),\(short(p.z))\n" }
            sections += "*ELEMENT,TYPE=C3D10,ELSET=PART\(i)\n"
            for e in body.mesh.elements { number += 1; sections += "\(number),\(e.map { String(body.start + $0 + 1) }.joined(separator: ","))\n" }
            sections += "*MATERIAL,NAME=M\(i)\n*ELASTIC\n\(body.material.stiffness),\(body.material.poisson)\n*SOLID SECTION,ELSET=PART\(i),MATERIAL=M\(i)\n"
        }
        // a point that moves with the triangle, and a spring to it. Where that point is drawn only gives the spring its direction
        var sets: [Double: [String]] = [:], loads = main.loads, glue: [Double: [String]] = [:]
        for (i, link) in links.enumerated() where closed[i] {
            let own = count + 1 + i, body = bodies[link.first], at = body.mesh.points[link.point - body.start] + link.way
            place += "\(own),\(short(at.x)),\(short(at.y)),\(short(at.z))\n"
            for axis in 1...3 {
                let terms = ["\(own),\(axis),-1."] + link.others.map { "\($0.point + 1),\(axis),\(short($0.share))" }
                ties += "*EQUATION\n\(terms.count)\n" + stride(from: 0, to: terms.count, by: 4).map { terms[$0..<min($0 + 4, terms.count)].joined(separator: ",") }.joined(separator: "\n") + "\n"
            }
            if link.glued { glue[link.stiffness, default: []].append("\(link.point + 1),\(own)") } else {
                sets[link.stiffness, default: []].append("\(link.point + 1),\(own)")
                // the spring starts to push when the room between them is used up
                loads[link.point, default: .zero] += link.way * (link.stiffness * link.gap)
                for o in link.others { loads[o.point, default: .zero] += link.way * (-link.stiffness * link.gap * o.share) }
            }
        }
        var set = 0
        func springs(_ type: String, _ ends: [String], _ way: String, _ k: Double) {
            set += 1
            rigid += "*ELEMENT,TYPE=\(type),ELSET=K\(set)\n"
            for e in ends { number += 1; rigid += "\(number),\(e)\n" }
            let stiffness = short(k)  // a whole number without a point isn't taken for a stiffness
            rigid += "*SPRING,ELSET=K\(set)\n\(way)\n\(stiffness)\(stiffness.contains { ".e".contains($0) } ? "" : ".")\n"
        }
        for (k, ends) in sets.sorted(by: { $0.key < $1.key }) { springs("SPRINGA", ends, "", k) }
        for (k, ends) in glue.sorted(by: { $0.key < $1.key }) { for axis in 1...3 { springs("SPRING2", ends, "\(axis),\(axis)", k) } }
        let loose = bodies.dropFirst().flatMap { anchors($0) }.map { "\($0 + 1)" }
        for axis in 1...3 { springs("SPRING1", loose, "\(axis)", weak) }
        return text + (place == "*NODE\n" ? "" : place) + sections + rigid + ties + main.end(loads)
    }

    // the parts not in the group yet that a body here moves into, by more than what doesn't matter
    func reached(_ shapes: [String: TriangleGrid], _ moves: [V3]) -> Set<String> {
        let most = bodies[0].mesh.skin.joined().reduce(0) { max($0, moves[$1].length) }, least = max(1e-6, most * 0.02)
        var found = Set<String>()
        for body in bodies {
            for (n, normal, _) in Self.sides(body.mesh) {
                let travel = moves[body.start + n].dot(normal)
                guard travel > least else { continue }
                let from = (body.shape.nearest(body.mesh.points[n], within: Self.back) ?? body.mesh.points[n]) - normal * Self.back
                for (name, shape) in shapes where !found.contains(name) && shape.hit(from: from, along: normal, within: travel - least + Self.back) != nil { found.insert(name) }
            }
        }
        return found
    }

    // Which links push after this answer, and whether that is what it was worked out with. What is left over must
    // be small beside all that is pushed
    func settle(_ depth: [Double], _ closed: [Bool], most: Double) -> (closed: [Bool], settled: Bool) {
        let next = links.indices.map { links[$0].glued || depth[$0] > 0 }
        var pushed = 0.0, pulled = 0.0, into = 0.0
        for i in links.indices where !links[i].glued {
            if closed[i] { if depth[i] > 0 { pushed += links[i].stiffness * depth[i] } else { pulled -= links[i].stiffness * depth[i] } } else { into = max(into, depth[i]) }
        }
        return (next, next == closed || (pulled <= 0.01 * pushed && into <= 0.01 * most))
    }

    // How far to go from one answer to the next, 0 to 1. The springs that only push make this a bowl, so between two answers
    // there is one lowest place, and each round ends lower than the one before it. An answer is in balance with the pushes
    // it was worked out with, so how steep it is follows from the links alone.
    // depth and push of each link, at the first answer and at the second
    func step(from: (depth: [Double], push: [Double]), to: (depth: [Double], push: [Double])) -> Double {
        func slope(_ t: Double) -> Double {
            links.indices.reduce(0) { sum, i in
                if links[i].glued { return sum }
                let change = to.depth[i] - from.depth[i]
                return sum + (links[i].stiffness * max(0, from.depth[i] + t * change) - from.push[i] - t * (to.push[i] - from.push[i])) * change
            }
        }
        guard slope(1) > 0 else { return 1 }
        var low = 0.0, high = 1.0
        for _ in 0..<40 { let mid = (low + high) / 2; if slope(mid) > 0 { high = mid } else { low = mid } }
        return max(low, 1e-3)
    }

    // what one part that holds the tested one has to bear
    func support(_ index: Int, _ moves: [V3], _ stress: [Double], closed: [Bool]) -> SimulationResult.Support {
        let body = bodies[index]
        var pushes: [(force: V3, moved: V3)] = []
        for (i, link) in links.enumerated() where closed[i] {
            let force = link.push(moves)
            if link.second == index { pushes.append((force, link.others.reduce(V3.zero) { $0 + moves[$1.point] * $1.share })) }
            if link.first == index { pushes.append((-force, moves[link.point])) }
        }
        // the way it is pushed hardest: between two sides, or against whatever is behind it
        func pushed(_ way: V3) -> Double { pushes.reduce(0) { $0 + max(0, $1.force.dot(way)) } }
        let ways = [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)] + main.presses.map(\.way)
        let way = (ways + ways.map { -$0 }).max { pushed($0) < pushed($1) }!, force = pushed(way), back = pushed(-way)
        let mean = Set(body.mesh.elements.joined()).reduce((V3.zero, 0.0)) { ($0.0 + moves[body.start + $1], $0.1 + 1) }
        func moved(_ way: V3, _ all: Double) -> Double { all > 0 ? pushes.reduce(0) { $0 + max(0, $1.force.dot(way)) * $1.moved.dot(way) } / all : 0 }
        let squash = back > 0.05 * force ? moved(way, force) + moved(-way, back) : force > 0 ? moved(way, force) - mean.0.dot(way) / mean.1 : 0

        var result = SimulationResult.Support(part: body.name, force: force, squash: max(0, squash))
        (result.points, result.triangles, result.moves, result.stress) = body.mesh.drawn(Array(moves[body.start..<body.start + body.mesh.points.count]), Array(stress[body.start..<body.start + body.mesh.points.count]))
        if let n = Set(body.mesh.skin.flatMap { $0.prefix(3) }).max(by: { stress[body.start + $0] < stress[body.start + $1] }) {
            result.worst = .init(value: stress[body.start + n], point: body.mesh.points[n].array)
        }
        return result
    }
}
