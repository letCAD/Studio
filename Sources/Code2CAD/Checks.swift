import Foundation
import OCCTSwift
import LetCAD
import Code2CADCore
import MeshFit

struct BuildError: Error, CustomStringConvertible {
    let description: String
    init(_ step: String) { description = "Stopped at: \(step)" }
}

func mm(_ v: Double) -> String { String(format: "%.2f", v) }

// nil when the check itself failed
func overlap(_ a: Shape, _ b: Shape) -> Double? {
    guard let common = a & b else { return nil }
    return common.solidCount == 0 ? 0 : common.volume
}

// every triangle edge must be shared by exactly two triangles
func openEdges(_ shape: Shape) -> Int? {
    guard let mesh = shape.mesh(linearDeflection: 0.02) else { return nil }
    var ids: [SIMD3<Int>: Int] = [:]
    let points = mesh.vertices.map { v -> Int in
        let key = SIMD3(Int((v.x * 1000).rounded()), Int((v.y * 1000).rounded()), Int((v.z * 1000).rounded()))
        if let id = ids[key] { return id }
        ids[key] = ids.count
        return ids.count - 1
    }
    var uses: [SIMD2<Int>: Int] = [:]
    let indices = mesh.indices.map { points[Int($0)] }
    for i in stride(from: 0, to: indices.count, by: 3) {
        let t = (indices[i], indices[i + 1], indices[i + 2])
        if t.0 == t.1 || t.1 == t.2 || t.0 == t.2 { continue }
        for (a, b) in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] { uses[SIMD2(min(a, b), max(a, b)), default: 0] += 1 }
    }
    return uses.values.count { $0 != 2 }
}

// whether `code2cad.json` wants a pair measured: every one with a printed part, unless it's skipped
private func checkedPairs(_ a: Assembly, _ rule: Config.ClearanceRule?) -> (String, String) -> Bool {
    let printed = Set(a.parts.map(\.0))
    return { x, y in
        guard rule?.references == true || printed.contains(x) || printed.contains(y) else { return false }
        return !(rule?.skip ?? []).contains { matches(pair: $0, x, y) }
    }
}

// Every printed part against every other part, and the pairs the model lists as clashes: overlaps fail the build,
// unless the pair is in `clearance.pressed`,
// and so do gaps below `clearance.gap` when `clearance.strict` is set. Pairs nearer than the larger of the gap and
// 1 mm are reported, so the viewer can show what a bigger gap would catch without building again.
func checkFit(_ a: Assembly, _ rule: Config.ClearanceRule?, into out: URL, since: Date) throws -> (Report.Clearance, [String]) {
    let gap = rule?.gap ?? 0.2
    let reach = max(gap, 1)
    let checked = checkedPairs(a, rule)
    let shapes = (a.parts + a.references).map { (name: $0.0, shape: $0.1) }
    var (found, failed) = LetCAD.fits(shapes, within: reach, checked: checked) { progress("checks", $0, $1, since: since) }

    // the model's own list: only the pairs not measured above, such as two bought parts
    let measured = Dictionary(shapes.map { (ObjectIdentifier($0.shape), $0.name) }, uniquingKeysWith: { first, _ in first })
    for (name, first, second) in a.clashes {
        if let x = measured[ObjectIdentifier(first)], let y = measured[ObjectIdentifier(second)], checked(x, y) { continue }
        let sides = name.components(separatedBy: " / ")
        let (x, y) = sides.count == 2 ? (sides[0], sides[1]) : (name, "")
        guard let volume = overlap(first, second) else { failed.append(name); continue }
        if volume > 0.01 { found.append(Fit(a: x, b: y, kind: .overlap, distance: 0, volume: volume, points: nil, common: first & second)) }
    }

    let files = FileManager.default
    try files.createDirectory(at: out.appendingPathComponent("clearance"), withIntermediateDirectories: true)
    var problems = failed.map { "could not check \($0)" }
    var list: [Report.Fit] = []
    for (n, fit) in found.enumerated() {
        let meant = fit.kind == .overlap ? rule?.pressed : rule?.touching
        let expected = (meant ?? []).contains { matches(pair: $0, fit.a, fit.b) }
        var file: String?
        if let common = fit.common {
            file = "clearance/\(n).stl"
            try? Exporter.writeSTL(shape: common, to: out.appendingPathComponent(file!), deflection: 0.02)
        }
        let points = fit.points.map { [[$0.0.x, $0.0.y, $0.0.z], [$0.1.x, $0.1.y, $0.1.z]] }
        list.append(.init(a: fit.a, b: fit.b, kind: fit.kind.rawValue, distance: fit.distance, volume: fit.volume, points: points, file: file, expected: expected))
        let pair = fit.b.isEmpty ? fit.a : "\(fit.a) / \(fit.b)"
        if fit.kind == .overlap { if !expected { problems.append("overlap \(pair): \(mm(fit.volume)) mm3") } }
        else if rule?.strict == true, !expected, fit.distance < gap {
            problems.append(fit.kind == .touch ? "\(pair) touch, keep \(mm(gap)) mm" : "gap \(pair): \(mm(fit.distance)) mm, keep \(mm(gap)) mm")
        }
    }
    // worst first: overlaps by volume, then the nearest
    list.sort { ($0.kind == "overlap" ? -$0.volume : $0.distance) < ($1.kind == "overlap" ? -$1.volume : $1.distance) }
    return (Report.Clearance(gap: gap, reach: reach, fits: list), problems)
}

// a part as the STL file the build just wrote, for the quick checks; mesh is nil when it couldn't be read
struct BuiltMesh {
    let name: String, mesh: PartMesh?, deflection: Double

    init(_ name: String, _ file: URL, deflection: Double) {
        (self.name, self.deflection) = (name, deflection)
        mesh = (try? Data(contentsOf: file)).flatMap(PartMesh.init(stl:))
    }
}

extension PartMesh {
    convenience init?(_ shape: Shape, deflection: Double) {
        guard let made = shape.mesh(linearDeflection: deflection) else { return nil }
        let corners = made.vertices
        self.init(made.indices.flatMap { [corners[Int($0)].x, corners[Int($0)].y, corners[Int($0)].z] })
    }
}

// How far apart two shapes are when their meshes can't tell whether that is `limit`: OpenCascade measures only the faces
// whose meshes come that near, the nearest first. It stops at the first that is too near, as the answer is known then.
// nil when that takes longer than two seconds
func exactGap(_ a: (shape: Shape, mesh: BuiltMesh), _ b: (shape: Shape, mesh: BuiltMesh), limit: Double) -> (distance: Double, points: (SIMD3<Double>, SIMD3<Double>))? {
    let started = Date(), reach = limit + a.mesh.deflection + b.mesh.deflection
    func near(_ one: (shape: Shape, mesh: BuiltMesh), _ others: [PartMesh]) -> [(shape: Shape, mesh: PartMesh)] {
        one.shape.subShapes(ofType: .face).compactMap { face in
            guard let box = face.bounds, case let others = others.filter({ $0.isNear(box.min, box.max, within: reach) }), !others.isEmpty,
                  let mesh = PartMesh(face, deflection: one.mesh.deflection), others.contains(where: { mesh.distance(to: $0, within: reach) != nil }) else { return nil }
            return (face, mesh)
        }
    }
    guard let other = b.mesh.mesh else { return nil }
    let left = near(a, [other]), right = near(b, left.map(\.mesh))
    var pairs: [(a: Shape, b: Shape, distance: Double)] = []
    for x in left {
        for y in right { if let d = x.mesh.distance(to: y.mesh, within: reach) { pairs.append((x.shape, y.shape, d)) } }
        if Date().timeIntervalSince(started) > 2 { return nil }
    }
    var best: (distance: Double, points: (SIMD3<Double>, SIMD3<Double>))?
    for pair in pairs.sorted(by: { $0.distance < $1.distance }) {
        guard Date().timeIntervalSince(started) < 2, let d = pair.a.distance(to: pair.b) else { return nil }
        if d.distance < best?.distance ?? .infinity { best = (d.distance < 1e-3 ? 0 : d.distance, (d.pointOnShape1, d.pointOnShape2)) }
        if d.distance < limit - 1e-6 { break }
    }
    return best
}

// The same pairs measured on the STL files the build just wrote, for the viewers: a moment, where OpenCascade can take
// minutes. It says how deep parts go into each other and not how much they share. Parts that go in by less than
// `shallow` are listed as touching, as a mesh can stick out of its shape by that where a thread ends
func checkFitQuickly(_ a: Assembly, _ rule: Config.ClearanceRule?, meshes built: [BuiltMesh], since: Date) -> (Report.Clearance, [String]) {
    let gap = rule?.gap ?? 0.2, reach = max(gap, 1), shallow = 0.15
    let checked = checkedPairs(a, rule)
    progress("checks", 0, 1, since: since)
    var problems: [String] = []
    let meshes = built.compactMap { part -> (name: String, mesh: PartMesh, deflection: Double)? in
        guard let mesh = part.mesh else {
            problems.append("could not check \(part.name)")
            return nil
        }
        return (part.name, mesh, part.deflection)
    }
    var list: [Report.Fit] = []
    func measure(_ x: String, _ y: String, _ one: PartMesh, _ other: PartMesh, tolerance: Double, overlapOnly: Bool = false) {
        guard let fit = MeshFit(one, other, within: reach, tolerance: tolerance) else { return }
        let kind = fit.kind == .overlap && fit.depth < shallow ? .touch : fit.kind
        if overlapOnly, kind != .overlap { return }
        let expected = ((kind == .overlap ? rule?.pressed : rule?.touching) ?? []).contains { matches(pair: $0, x, y) }
        let points = [fit.points.0, fit.points.1].map { [$0.x, $0.y, $0.z] }
        list.append(.init(a: x, b: y, kind: kind.rawValue, distance: fit.distance, volume: 0, points: points, file: nil, expected: expected, depth: fit.depth > 0 ? fit.depth : nil))
        let pair = y.isEmpty ? x : "\(x) / \(y)"
        if kind == .overlap { if !expected { problems.append("overlap \(pair): \(mm(fit.depth)) mm deep") } }
        else if rule?.strict == true, !expected, fit.distance < gap {
            problems.append(kind == .touch ? "\(pair) touch, keep \(mm(gap)) mm" : "gap \(pair): \(mm(fit.distance)) mm, keep \(mm(gap)) mm")
        }
    }
    for (i, one) in meshes.enumerated() {
        for other in meshes[(i + 1)...] where checked(one.name, other.name) {
            measure(one.name, other.name, one.mesh, other.mesh, tolerance: one.deflection + other.deflection)
        }
    }
    // the model's own list, as in checkFit: its shapes can be others than the parts
    let names = Dictionary((a.parts + a.references).map { (ObjectIdentifier($0.1), $0.0) }, uniquingKeysWith: { first, _ in first })
    for (name, first, second) in a.clashes {
        if let x = names[ObjectIdentifier(first)], let y = names[ObjectIdentifier(second)], checked(x, y) { continue }
        let sides = name.components(separatedBy: " / ")
        func mesh(_ shape: Shape) -> PartMesh? {
            if let known = names[ObjectIdentifier(shape)] { return meshes.first { $0.name == known }?.mesh }
            return PartMesh(shape, deflection: 0.05)
        }
        guard let one = mesh(first), let other = mesh(second) else { problems.append("could not check \(name)"); continue }
        measure(sides.count == 2 ? sides[0] : name, sides.count == 2 ? sides[1] : "", one, other, tolerance: 0.1, overlapOnly: true)
    }
    list.sort { ($0.kind == "overlap" ? -($0.depth ?? 0) : $0.distance) < ($1.kind == "overlap" ? -($1.depth ?? 0) : $1.distance) }
    return (Report.Clearance(gap: gap, reach: reach, fits: list, quick: true), problems)
}
