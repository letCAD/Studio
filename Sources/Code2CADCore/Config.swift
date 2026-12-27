import Foundation

// code2cad.json next to the project's Package.swift: what the viewer shows, none of it is geometry
public struct Config: Codable, Sendable {
    public struct LayerRule: Codable, Sendable {
        public var label: String
        public var color: String  // "#5b8ec4"
        public var printed: Bool?
        public var visible: Bool?
        public var code: [String]?  // file, and text to find in it
        public var parts: [String]  // part names, * matches anything
    }
    public struct PartRule: Codable, Sendable {
        public var match: String
        public var explode: [Double]?
        public var color: String?
    }
    public struct ViewRule: Codable, Sendable {
        public var label: String
        public var from: [Double]
    }
    // how near parts may come, checked between every pair in exact builds
    public struct ClearanceRule: Codable, Sendable {
        public var gap: Double?  // mm: parts nearer than this are shown in orange, 0.2 by default
        public var strict: Bool?  // a gap below it fails the build too, not only an overlap
        public var touching: [String]?  // pairs meant to touch or sit close, "battery / housing", * matches anything
        public var pressed: [String]?  // pairs meant to overlap a little: ribs that grip, a barb that snaps under a rim
        public var skip: [String]?  // pairs or parts never checked, "wiring_*" or "cap / thread*"
        public var references: Bool?  // check bought parts against each other too, not only against printed parts
    }
    public var title: String?
    public var model: String?  // the type holding all sizes, Model by default
    public var groups: [String]?  // order of the size groups
    public var anchors: [String: [String]]?  // by axis x, y or z: model properties that are positions, to line up parts that only moved
    public var views: [ViewRule]?
    public var layers: [LayerRule]?
    public var parts: [PartRule]?
    public var clearance: ClearanceRule?

    public static func file(in project: URL) -> URL { project.appendingPathComponent("code2cad.json") }

    // no file is an empty config
    public static func load(_ project: URL) throws -> Config {
        let file = file(in: project)
        guard let data = try? Data(contentsOf: file) else { return Config() }
        do { return try JSONDecoder().decode(Config.self, from: data) } catch { throw ConfigError("code2cad.json: \(error)") }
    }

    public var modelName: String { model ?? "Model" }
}

public struct ConfigError: Error, CustomStringConvertible {
    public let description: String
    public init(_ text: String) { description = text }
}

// * matches any text
public func matches(_ pattern: String, _ name: String) -> Bool {
    let parts = pattern.split(separator: "*", omittingEmptySubsequences: false).map(String.init)
    guard parts.count > 1 else { return pattern == name }
    guard name.hasPrefix(parts[0]), name.hasSuffix(parts[parts.count - 1]) else { return false }
    var rest = name.dropFirst(parts[0].count).dropLast(parts[parts.count - 1].count)
    if parts[0].count + parts[parts.count - 1].count > name.count { return false }
    for middle in parts.dropFirst().dropLast() where !middle.isEmpty {
        guard let found = rest.range(of: middle) else { return false }
        rest = rest[found.upperBound...]
    }
    return true
}

// "a / b" matches that pair either way round, a single name any pair it is in
public func matches(pair pattern: String, _ a: String, _ b: String) -> Bool {
    let sides = pattern.components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }
    if sides.count == 2 { return (matches(sides[0], a) && matches(sides[1], b)) || (matches(sides[0], b) && matches(sides[1], a)) }
    return matches(pattern, a) || matches(pattern, b)
}

public func color(_ hex: String) -> Int? { Int(hex.hasPrefix("#") ? String(hex.dropFirst()) : hex, radix: 16) }
