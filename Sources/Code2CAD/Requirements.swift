import Code2CADCore
import Foundation
import OCCTSwift
import LetCAD
import MeshFit

extension Report {
    // a `// code2cad: requirement` of the code, and whether the exact build meets it
    public struct Requirement: Codable {
        public let key, group, label, file: String
        public let line: Int  // of its let, from 0
        public let value: Double  // mm
        public let check: String?  // wall or gap, nil when it drives the geometry and is only shown
        public let parts: [String]
        public var status: String  // drives, met, failed, unsure when the quick check can't tell, or unchecked in drafts and focused builds
        public var measured: Double? = nil  // the thinnest wall or the nearest gap found, mm
        public var spots: [Spot] = []  // where it fails, worst first
        public var place: Spot? = nil  // where `measured` was, also when it is met
        public var note: String? = nil  // why it couldn't be checked
    }
    public struct Spot: Codable {
        public let part: String
        public let other: String?  // the other part of a gap
        public let value: Double  // mm
        public let points: [[Double]]  // where the wall was measured through, or the nearest point on each part
    }
}

// Each requirement against the built parts: `wall` measures how thick the parts are, `gap` how far apart the pairs are.
// A requirement not met is a problem, so `c2c build` exits with 1 and CI fails. With the meshes of the parts and references
// they are measured on those, in a moment where OpenCascade can take a minute on two detailed parts
func checkRequirements(_ marks: [RequirementMark], _ a: Assembly, meshes: [BuiltMesh]? = nil, since: Date) -> ([Report.Requirement], [String]) {
    var problems: [String] = []
    var out: [Report.Requirement] = []
    let all = a.parts + a.references
    let spot = { (part: String, other: String?, value: Double, points: (SIMD3<Double>, SIMD3<Double>)) in
        Report.Spot(part: part, other: other, value: value, points: [list(points.0), list(points.1)])
    }
    // nil when it couldn't be measured
    func walls(_ i: Int, _ limit: Double) -> (thinnest: Report.Spot?, spots: [Report.Spot])? {
        let part = all[i].0
        if let meshes {
            guard let mesh = meshes[i].mesh, !mesh.isEmpty else { return nil }
            let found = mesh.walls(thinnerThan: limit)
            return (found.thinnest.map { spot(part, nil, $0.thickness, $0.points) }, found.thin.map { spot(part, nil, $0.thickness, $0.points) })
        }
        guard let found = LetCAD.walls(of: all[i].1, thinnerThan: limit) else { return nil }
        return (found.thinnest.map { spot(part, nil, $0.thickness, $0.points) }, found.spots.map { spot(part, nil, $0.thickness, $0.points) })
    }
    // error: how far off that can be
    func gap(_ i: Int, _ j: Int, _ limit: Double) -> (spot: Report.Spot, error: Double)? {
        if let meshes {
            guard let one = meshes[i].mesh, let other = meshes[j].mesh else { return nil }
            let error = meshes[i].deflection + meshes[j].deflection
            guard let fit = MeshFit(one, other, within: .infinity, tolerance: error) else { return nil }
            if fit.kind != .overlap, abs(fit.distance - limit) <= error, let d = exactGap((all[i].1, meshes[i]), (all[j].1, meshes[j]), limit: limit) {
                return (spot(all[i].0, all[j].0, d.distance, d.points), 0)
            }
            return (spot(all[i].0, all[j].0, fit.distance, fit.points), fit.kind == .overlap ? 0 : error)
        }
        guard let d = all[i].1.distance(to: all[j].1) else { return nil }
        // nearer than a micron is touching, or one inside the other
        return (spot(all[i].0, all[j].0, d.distance < 1e-3 ? 0 : d.distance, (d.pointOnShape1, d.pointOnShape2)), 0)
    }
    for (n, mark) in marks.enumerated() {
        var r = entry(mark, status: mark.check == nil ? "drives" : "met")
        let name = "\(mark.group): \(mark.label)"
        progress("requirements", n, marks.count, since: since)
        switch mark.check {
        case nil:
            break
        case .wall?:
            let parts = a.parts.indices.filter { i in mark.parts.isEmpty || mark.parts.contains { matches($0, a.parts[i].0) } }
            if parts.isEmpty {
                r.status = "failed"
                r.note = "No part that is made is named \(mark.parts.joined(separator: ", "))"
                break
            }
            var spots: [Report.Spot] = []
            for i in parts {
                guard let found = walls(i, mark.value) else {
                    r.status = "failed"
                    r.note = "\(all[i].0) could not be meshed to measure its walls"
                    continue
                }
                if let thinnest = found.thinnest, thinnest.value < r.measured ?? .infinity {
                    (r.measured, r.place) = (thinnest.value, thinnest)
                }
                spots += found.spots
            }
            r.spots = Array(spots.sorted { $0.value < $1.value }.prefix(12))
            if !r.spots.isEmpty { r.status = "failed" }
        case .gap?:
            var pairs: [(Int, Int)] = []
            for i in all.indices {
                for j in all.indices where j > i && mark.parts.contains(where: { matches(pair: $0, all[i].0, all[j].0) }) { pairs.append((i, j)) }
            }
            if pairs.isEmpty {
                r.status = "failed"
                r.note = "No parts make the pair \(mark.parts.joined(separator: ", "))"
                break
            }
            var spots: [Report.Spot] = []
            for (i, j) in pairs {
                guard let (found, error) = gap(i, j, mark.value) else {
                    r.status = "failed"
                    r.note = "\(all[i].0) / \(all[j].0) could not be measured"
                    continue
                }
                if found.value < r.measured ?? .infinity { (r.measured, r.place) = (found.value, found) }
                if found.value < mark.value - max(error, 1e-6) {
                    spots.append(found)
                } else if found.value < mark.value + error, r.status == "met" {
                    r.status = "unsure"
                }
            }
            r.spots = spots.sorted { $0.value < $1.value }
            if !r.spots.isEmpty { r.status = "failed" }
        }
        if r.status == "failed" {
            let worst = r.spots.first.map { s in
                s.other.map { "\(s.part) / \($0) only \(mm(s.value)) mm apart" } ?? "\(s.part) is \(mm(s.value)) mm thick at \(place(s.points[0]))"
            }
            problems.append("requirement \(name) \(mm(mark.value)) mm: \(worst ?? r.note ?? "not met")")
        }
        out.append(r)
    }
    if !marks.isEmpty { progress("requirements", marks.count, marks.count, since: since) }
    return (out, problems)
}

// as they are in the code, not checked: drafts and focused builds
func uncheckedRequirements(_ marks: [RequirementMark]) -> [Report.Requirement] {
    marks.map { entry($0, status: $0.check == nil ? "drives" : "unchecked") }
}

private func entry(_ mark: RequirementMark, status: String) -> Report.Requirement {
    Report.Requirement(key: mark.key, group: mark.group, label: mark.label, file: mark.file, line: mark.line, value: mark.value,
                       check: mark.check?.rawValue, parts: mark.parts, status: status)
}

private func list(_ p: SIMD3<Double>) -> [Double] { [p.x, p.y, p.z] }
private func place(_ p: [Double]) -> String { "(" + p.map { String(format: "%.1f", $0) }.joined(separator: ", ") + ")" }
