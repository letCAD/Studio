import Foundation
import OCCTSwift
import Shapes
import Code2CADCore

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

// Every printed part against every other part, and the pairs the model lists as clashes: overlaps fail the build,
// unless the pair is in `clearance.pressed`,
// and so do gaps below `clearance.gap` when `clearance.strict` is set. Pairs nearer than the larger of the gap and
// 1 mm are reported, so the viewer can show what a bigger gap would catch without building again.
func checkFit(_ a: Assembly, _ rule: Config.ClearanceRule?, into out: URL, since: Date) throws -> (Report.Clearance, [String]) {
    let gap = rule?.gap ?? 0.2
    let reach = max(gap, 1)
    let printed = Set(a.parts.map(\.0))
    let shapes = (a.parts + a.references).map { (name: $0.0, shape: $0.1) }
    func checked(_ x: String, _ y: String) -> Bool {
        guard rule?.references == true || printed.contains(x) || printed.contains(y) else { return false }
        return !(rule?.skip ?? []).contains { matches(pair: $0, x, y) }
    }
    var (found, failed) = Shapes.fits(shapes, within: reach, checked: checked) { progress("checks", $0, $1, since: since) }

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
