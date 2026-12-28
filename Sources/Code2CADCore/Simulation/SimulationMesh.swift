import Foundation

struct SimulationError: Error, CustomStringConvertible {
    let description: String
    var unclear: [String] = []  // places to pick again
    var bare: [String] = []  // parts without a material
    init(_ text: String, unclear: [String] = [], bare: [String] = []) { (description, self.unclear, self.bare) = (text, unclear, bare) }
}

// reads numbers out of the text files Gmsh and CalculiX write, which are too long for String
struct TextReader {
    let bytes: [UInt8]  // ends with a 0, for strtod
    var at = 0
    init(_ data: Data) { bytes = [UInt8](data) + [0] }
    var atEnd: Bool { at >= bytes.count - 1 }

    mutating func number() -> Double {
        bytes.withUnsafeBufferPointer { b in
            let start = UnsafeRawPointer(b.baseAddress! + at).assumingMemoryBound(to: CChar.self)
            var end: UnsafeMutablePointer<CChar>?
            let value = strtod(start, &end)
            at += end.map { UnsafePointer($0) - start } ?? 0
            return value
        }
    }
    mutating func integer() -> Int { Int(exactly: number()) ?? 0 }
    // the next line's first and last byte + 1
    mutating func line() -> Range<Int> {
        let start = at
        while at < bytes.count - 1, bytes[at] != 0x0a { at += 1 }
        defer { if at < bytes.count - 1 { at += 1 } }
        return start..<at
    }
    func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
    // a number in fixed columns: CalculiX leaves no space before a minus sign
    func number(_ range: Range<Int>) -> Double { range.upperBound < bytes.count ? Double(text(range).trimmingCharacters(in: .whitespaces)) ?? 0 : 0 }
}

// Gmsh's tetrahedra with 10 points, and the surface round them. The surface is worked out from the tetrahedra, so it
// always faces outwards; which face of the part each triangle is on comes from Gmsh
struct SimulationMesh {
    var points: [V3] = []  // by the file's numbers, from 0; ones that no tetrahedron uses are left in
    var elements: [[Int]] = []  // 10 each, in CalculiX's order
    var skin: [[Int]] = []  // 6 each: corners, then the middles of 1-2, 2-3 and 3-1
    var faces: [Int] = []  // of the part, one for each in skin

    // msh, version 2.2, as text
    init(_ data: Data) throws {
        var reader = TextReader(data)
        var numbers: [Int: Int] = [:]
        var marked: [[Int]: Int] = [:]  // the corners of a triangle: its face
        while !reader.atEnd {
            switch reader.text(reader.line()) {
            case "$Nodes":
                let count = reader.integer()
                points.reserveCapacity(count)
                for i in 0..<count {
                    numbers[reader.integer()] = i
                    points.append(V3(reader.number(), reader.number(), reader.number()))
                }
            case "$Elements":
                let count = reader.integer()
                for _ in 0..<count {
                    _ = reader.integer()
                    let type = reader.integer(), tags = (0..<reader.integer()).map { _ in reader.integer() }
                    if type == 9 {
                        let n = (0..<6).map { _ in numbers[reader.integer()] ?? 0 }
                        marked[n.prefix(3).sorted()] = tags.count > 1 ? tags[1] : 0
                    } else if type == 11 {
                        var n = (0..<10).map { _ in numbers[reader.integer()] ?? 0 }
                        n.swapAt(8, 9)  // Gmsh has these two the other way round
                        elements.append(n)
                    } else {
                        _ = reader.line()
                    }
                }
            default: break
            }
        }
        guard !elements.isEmpty else { throw SimulationError("Gmsh couldn't fill the part with a mesh") }
        // each side of a tetrahedron, facing out, with its middles; a side that only one has is on the surface
        let sides = [[0, 2, 1, 6, 5, 4], [0, 1, 3, 4, 8, 7], [1, 2, 3, 5, 9, 8], [2, 0, 3, 6, 7, 9]]
        var open: [[Int]: [Int]] = [:]
        for e in elements {
            for side in sides {
                let n = side.map { e[$0] }, key = n.prefix(3).sorted()
                if open.removeValue(forKey: key) == nil { open[key] = n }
            }
        }
        for (key, n) in open.sorted(by: { $0.key.lexicographicallyPrecedes($1.key) }) {
            skin.append(n)
            faces.append(marked[key] ?? 0)
        }
    }

    // the points on the surface
    var order: [Int] { Set(skin.joined()).sorted() }

    // the surface for the viewer: each triangle with 6 points is drawn as 4
    func drawn(_ moves: [V3], _ stress: [Double]) -> (points: [Double], triangles: [Int], moves: [Double], stress: [Double]) {
        let order = order, at = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) }), small = [[0, 3, 5], [3, 1, 4], [5, 4, 2], [3, 4, 5]]
        func round(_ v: Double, _ k: Double) -> Double { (v * k).rounded() / k }
        return (order.flatMap { points[$0].array.map { round($0, 1e4) } }, skin.flatMap { t in small.flatMap { $0.map { at[t[$0]]! } } },
                order.flatMap { moves[$0].array.map { round($0, 1e6) } }, order.map { round(stress[$0], 1e3) })
    }

    // what is inside, mm³
    var volume: Double {
        elements.reduce(0.0) { sum, e in
            let p = e.prefix(4).map { points[$0] }
            return sum + (p[1] - p[0]).dot((p[2] - p[0]).cross(p[3] - p[0])) / 6
        }
    }

    func triangle(_ i: Int) -> Triangle { Triangle(a: points[skin[i][0]], b: points[skin[i][1]], c: points[skin[i][2]]) }

    // Where a place clicked earlier is now. It has to face the same way and be about where it was, on the part as it was
    // or grown with it; nil when nothing is, or when two faces fit as well as each other
    func find(_ place: SimulationPlace, box: Box3) -> [Int]? {
        guard place.isWhole else { return nil }
        let normal = V3(place.normal).unit, far = max(1, box.size.length * 0.02)
        var best: [(distance: Double, triangle: Int, point: V3)] = []
        for target in [Box3(place.box).moved(V3(place.point), to: box), V3(place.point)] {
            var found: (distance: Double, triangle: Int, point: V3)?
            for i in skin.indices {
                let t = triangle(i)
                guard t.across.unit.dot(normal) > 0.7 else { continue }
                let near = t.nearest(target), distance = (near - target).length
                if distance < found?.distance ?? far { found = (distance, i, near) }
            }
            if let found { best.append(found) }
        }
        guard let first = best.min(by: { $0.distance < $1.distance }) else { return nil }
        if best.count == 2, faces[best[0].triangle] != faces[best[1].triangle], (best[0].point - best[1].point).length > far,
           abs(best[0].distance - best[1].distance) < far / 2 { return nil }
        guard let radius = place.radius else {
            let face = skin.indices.filter { faces[$0] == faces[first.triangle] }
            if let was = place.area, was > 0, !(1 / 3...3).contains(area(face) / was) { return nil }
            return face
        }
        // the triangles round the point that face the same way, reached from it across the surface, so not a wall's other side
        let close = Set(skin.indices.filter {
            let t = triangle($0)
            return t.across.unit.dot(normal) > 0.3 && ((t.a + t.b + t.c) * (1 / 3) - first.point).length <= radius
        }).union([first.triangle])
        var around: [Int: [Int]] = [:]
        for i in close { for n in skin[i].prefix(3) { around[n, default: []].append(i) } }
        var spot: Set = [first.triangle], next = [first.triangle]
        while let i = next.popLast() {
            for n in skin[i].prefix(3) { for j in around[n]! where spot.insert(j).inserted { next.append(j) } }
        }
        return spot.sorted()
    }

    func area(_ triangles: [Int]) -> Double { triangles.reduce(0) { $0 + triangle($1).across.length / 2 } }

    // how much of an even pressure over the triangles each point takes, 1 in all: for a side with 6 points it's all in the middles
    func shares(_ triangles: [Int]) -> [Int: Double] {
        let whole = area(triangles)
        var shares: [Int: Double] = [:]
        for i in triangles { for n in skin[i].suffix(3) { shares[n, default: 0] += triangle(i).across.length / 2 / whole / 3 } }
        return shares
    }
}

// What Gmsh is asked to do. The points are where to make the mesh finer, for spots smaller than its triangles.
// Straight sides: curved ones turn inside out round threads and small roundings
// view: a file with the sizes for a finer mesh, see SimulationRefine. around: the pieces round a circle, for a first mesh
func gmshScript(step: String, size: Double, around: Int = 0, view: String? = nil, spots: [(point: V3, radius: Double, fine: Double)]) -> String {
    var lines = ["Merge \"\(step)\";",
                 "Mesh.MeshSizeMax = \(size);", "Mesh.MeshSizeMin = \(view == nil ? size / 3 : 0);", "Mesh.MeshSizeFromCurvature = \(around);",
                 "Mesh.ElementOrder = 2;", "Mesh.SecondOrderLinear = 1;", "Mesh.SaveAll = 1;", "Mesh.Algorithm = 6;", "Mesh.Optimize = 1;",
                 "General.NumThreads = \(simulationThreads);"]
    for (i, spot) in spots.enumerated() {
        lines += ["Field[\(i + 1)] = Ball;", "Field[\(i + 1)].XCenter = \(spot.point.x);", "Field[\(i + 1)].YCenter = \(spot.point.y);",
                  "Field[\(i + 1)].ZCenter = \(spot.point.z);", "Field[\(i + 1)].Radius = \(spot.radius * 1.3);", "Field[\(i + 1)].Thickness = \(spot.radius * 3);",
                  "Field[\(i + 1)].VIn = \(min(size, spot.fine));", "Field[\(i + 1)].VOut = \(size);"]
    }
    var fields = spots.count
    if let view {
        fields += 1
        lines += ["Merge \"\(view)\";", "Field[\(fields)] = PostView;", "Field[\(fields)].ViewIndex = 0;",
                  "Mesh.MeshSizeExtendFromBoundary = 0;", "Mesh.MeshSizeFromPoints = 0;"]
    }
    if fields > 0 {
        lines += ["Field[\(fields + 1)] = Min;", "Field[\(fields + 1)].FieldsList = {\((1...fields).map(String.init).joined(separator: ", "))};",
                  "Background Field = \(fields + 1);"]
    }
    return lines.joined(separator: "\n") + "\n"
}

// some are left for the rest of the Mac
let simulationThreads = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount - 2))
