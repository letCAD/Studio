import Foundation

// How the viewers word the requirements of the code (`code2cad: requirement`): a line under each, and one for them all
public enum RequirementText {
    public struct Spot: Sendable {
        public let part: String
        public let other: String?  // the other part of a gap
        public let value: Double
        public init(part: String, other: String?, value: Double) { (self.part, self.other, self.value) = (part, other, value) }
    }

    public static func mm(_ value: Double) -> String { "\(numberText((value * 100).rounded() / 100)) mm" }

    // the line under a requirement, nil when there is nothing to add
    public static func detail(status: String, check: String?, measured: Double?, note: String?, spots: [Spot]) -> String? {
        switch status {
        case "drives": return "Drives the design"
        case "unchecked": return "Checked when the exact model is built"
        case "failed":
            guard let s = spots.first else { return note ?? "Not met" }
            let more = spots.count > 1 ? ", and \(spots.count - 1) more place\(spots.count > 2 ? "s" : "")" : ""
            let what = s.other.map { "\(s.part) / \($0) \(mm(s.value)) apart" } ?? "\(s.part) \(mm(s.value)) thick"
            return what.replacingOccurrences(of: "_", with: " ") + more
        default:
            return measured.map { "\(check == "wall" ? "Thinnest" : "Nearest") \(mm($0))" }
        }
    }

    // the panel's title line: "2 not met", "all 3 met"
    public static func summary(_ requirements: [(status: String, check: String?)]) -> String {
        let failed = requirements.filter { $0.status == "failed" }.count
        let checked = requirements.filter { $0.check != nil }.count
        if failed > 0 { return "\(failed) not met" }
        if requirements.contains(where: { $0.status == "unchecked" }) { return "checked in the exact build" }
        return checked == 0 ? "" : checked == 1 ? "met" : "all \(checked) met"
    }
}
