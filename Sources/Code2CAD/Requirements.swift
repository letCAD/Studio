import Code2CADCore
import Foundation
import OCCTSwift
import LetCAD

extension Report {
    // a `// code2cad: requirement` of the code, and whether the exact build meets it
    public struct Requirement: Codable {
        public let key, group, label, file: String
        public let line: Int  // of its let, from 0
        public let value: Double  // mm
        public let check: String?  // wall or gap, nil when it drives the geometry and is only shown
        public let parts: [String]
        public var status: String  // drives, met, failed, or unchecked in drafts and focused builds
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
// A requirement not met is a problem, so `c2c build` exits with 1 and CI fails.
func checkRequirements(_ marks: [RequirementMark], _ a: Assembly, since: Date) -> ([Report.Requirement], [String]) {
    var problems: [String] = []
    var out: [Report.Requirement] = []
    let all = a.parts + a.references
    for (n, mark) in marks.enumerated() {
        var r = entry(mark, status: mark.check == nil ? "drives" : "met")
        let name = "\(mark.group): \(mark.label)"
        progress("requirements", n, marks.count, since: since)
        switch mark.check {
        case nil:
            break
        case .wall?:
            let parts = mark.parts.isEmpty ? a.parts : a.parts.filter { p in mark.parts.contains { matches($0, p.0) } }
            if parts.isEmpty {
                r.status = "failed"
                r.note = "No part that is made is named \(mark.parts.joined(separator: ", "))"
                break
            }
            var spots: [Report.Spot] = []
            for (part, shape) in parts {
                guard let found = LetCAD.walls(of: shape, thinnerThan: mark.value) else {
                    r.status = "failed"
                    r.note = "\(part) could not be meshed to measure its walls"
                    continue
                }
                if let thinnest = found.thinnest, thinnest.thickness < r.measured ?? .infinity {
                    r.measured = thinnest.thickness
                    r.place = Report.Spot(part: part, other: nil, value: thinnest.thickness, points: [list(thinnest.points.0), list(thinnest.points.1)])
                }
                spots += found.spots.map { Report.Spot(part: part, other: nil, value: $0.thickness, points: [list($0.points.0), list($0.points.1)]) }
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
                let (x, y) = (all[i], all[j])
                guard let d = x.1.distance(to: y.1) else {
                    r.status = "failed"
                    r.note = "\(x.0) / \(y.0) could not be measured"
                    continue
                }
                // nearer than a micron is touching, or one inside the other
                let gap = d.distance < 1e-3 ? 0 : d.distance
                if gap < r.measured ?? .infinity {
                    r.measured = gap
                    r.place = Report.Spot(part: x.0, other: y.0, value: gap, points: [list(d.pointOnShape1), list(d.pointOnShape2)])
                }
                if gap < mark.value - 1e-6 {
                    spots.append(Report.Spot(part: x.0, other: y.0, value: gap, points: [list(d.pointOnShape1), list(d.pointOnShape2)]))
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
