import StudioCore
import Foundation
import Kernel
import LetCAD

// What the generated runner adds to the project's model type. The project itself never sees it
public protocol Design: SendableMetatype {
    init()
    static var parameters: [Parameter<Self>] { get }
    // whether the model has a build(draft:) of its own, whose drafts can be anything
    static var hasOwnDraft: Bool { get }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly  // only: the parts to build, nil for all
    // the instant preview as JSON, from the LetCAD library, for a model whose `body` is written with it.
    // only: the parts focused in the viewer, nil for all; a body that takes `only:` describes just those
    func preview(only: Set<String>?) -> String?
    // the edge rule a click on the model means, as JSON, from the LetCAD library; nil when the body isn't written with it
    func pick(_ request: String, only: Set<String>?) -> String?
    // the parts with a colour in the letCAD code, by name
    func paints(only: Set<String>?) -> [String: PartPaint]
    // the parts whose material is in the letCAD code, by name
    func materials(only: Set<String>?) -> [String: PartMaterial]
}

// named here too, for the generated runner, which only imports StudioServer
public typealias PartPaint = StudioCore.PartPaint
public typealias PartMaterial = StudioCore.PartMaterial

extension PartMaterial {
    init(_ m: LetCAD.Material) { self.init(name: m.name, stiffness: m.stiffness, strength: m.strength, poisson: m.poisson, code: m.code) }

    public static func byPart(_ parts: [LetCAD.PartMaterial]) -> [String: PartMaterial] {
        Dictionary(parts.map { part in
            var m = PartMaterial(part.material)
            (m.owner, m.file, m.line, m.column) = (part.owner, part.at?.file, part.at?.line, part.at?.column)
            return (part.name, m)
        }, uniquingKeysWith: { a, _ in a })
    }
}

extension Design {
    public static var hasOwnDraft: Bool { true }
    public func preview(only: Set<String>?) -> String? { nil }
    public func pick(_ request: String, only: Set<String>?) -> String? { nil }
    public func paints(only: Set<String>?) -> [String: PartPaint] { [:] }
    public func materials(only: Set<String>?) -> [String: PartMaterial] { [:] }
}

// everything one build of the model gives
public struct Assembly {
    public var parts: [(String, Shape)]  // made, exported and checked
    public var references: [(String, Shape)]  // bought or existing, only shown
    public var clashes: [(String, Shape, Shape)]  // must not overlap, checked in exact builds
    public var notes, info: [String]
    var saysOutside = false  // the info is only the size of all the printed parts
    // the other parts were made before, with the notes and info that are the model's own
    @TaskLocal static var isRest = false
    public var title: String? = nil  // when code2cad.json has none
    public var owners: [String: String]? = nil  // the struct each part is made by, for a layer of its own where code2cad.json has none
    public var anchors: [String: [Double]]?  // positions by axis, to line up parts that only moved when a size changes

    public init(parts: [(String, Shape)], references: [(String, Shape)], clashes: [(String, Shape, Shape)], notes: [String], info: [String], anchors: [String: [Double]]?) {
        (self.parts, self.references, self.clashes, self.notes, self.info, self.anchors) = (parts, references, clashes, notes, info, anchors)
    }
}

// a size that can be changed with a slider in the viewer
public struct Parameter<D> {
    public let key, group, label: String
    public let range: ClosedRange<Double>
    public let path: WritableKeyPath<D, Double>
    let written: PartialKeyPath<D>  // the property in the code, which `path` reads as a Double when it is a Bool or an Int
    public let toggle: Bool  // 0 or 1, or false or true, shown as a switch
    public let choices: [Double]?  // the only values allowed, shown as buttons or a menu
    public private(set) var names, titles: [String]?  // an enum's cases, whose places are the choices, and how they're shown
    public private(set) var isWhole = false  // a count, an Int in the code
    public var isAdvanced = false  // a tuning size, folded away in the viewer until asked for

    public init(_ key: String, _ group: String, _ label: String, _ range: ClosedRange<Double>, _ path: WritableKeyPath<D, Double>, toggle: Bool = false, choices: [Double]? = nil) {
        self.written = path
        (self.key, self.group, self.label, self.range, self.path, self.toggle, self.choices) = (key, group, label, range, path, toggle, choices)
    }

    // `.size(…).advanced()`: folded away with the tuning sizes
    public func advanced() -> Self {
        var p = self
        p.isAdvanced = true
        return p
    }

    // `.size(…).whole()`: only whole numbers, for a count
    public func whole() -> Self {
        var p = self
        p.isWhole = true
        return p
    }

    private var isBool: Bool { written is WritableKeyPath<D, Bool> }

    public func allows(_ value: Double) -> Bool { isBool ? value == 0 || value == 1 : isWhole && value != value.rounded() ? false : choices?.contains(value) ?? range.contains(value) }

    public static func size(_ key: String, _ group: String, _ label: String, _ range: ClosedRange<Double>, _ path: WritableKeyPath<D, Double>) -> Self {
        Self(key, group, label, range, path)
    }

    public static func toggle(_ key: String, _ group: String, _ label: String, _ path: WritableKeyPath<D, Double>) -> Self {
        Self(key, group, label, 0...1, path, toggle: true)
    }

    // a Bool is told and reported as 1 or 0, so every size stays a number to the viewers
    public static func toggle(_ key: String, _ group: String, _ label: String, _ path: WritableKeyPath<D, Bool>) -> Self {
        Self(key, group, label, isOn: path)
    }

    private init(_ key: String, _ group: String, _ label: String, isOn: WritableKeyPath<D, Bool>) {
        written = isOn
        (self.key, self.group, self.label, range, path, toggle, choices) = (key, group, label, 0...1, isOn.appending(path: \.asNumber), true, nil)
    }

    // choices from small to large, at least two
    public static func choice(_ key: String, _ group: String, _ label: String, _ choices: [Double], _ path: WritableKeyPath<D, Double>) -> Self {
        Self(key, group, label, choices.first!...choices.last!, path, choices: choices)
    }

    // a choice by name, told and reported as the place of the case: (name, title)
    public static func choice(_ key: String, _ group: String, _ label: String, _ cases: [(String, String)], _ path: WritableKeyPath<D, Double>) -> Self {
        var p = Self(key, group, label, 0...Double(cases.count - 1), path, choices: cases.indices.map(Double.init))
        (p.names, p.titles) = (cases.map(\.0), cases.map(\.1))
        return p
    }

    // the same where the model has the enum itself, values being its cases in that order
    public static func choice<E: Hashable>(_ key: String, _ group: String, _ label: String, _ cases: [(String, String)], _ path: WritableKeyPath<D, E>, _ values: [E]) -> Self {
        let place = choice(key, group, label, cases, path.appending(path: \.[placeIn: values]))
        var p = Self(place, written: path)
        (p.names, p.titles) = (place.names, place.titles)
        return p
    }

    private init(_ p: Self, written: PartialKeyPath<D>) {
        self.written = written
        (key, group, label, range, path, toggle, choices) = (p.key, p.group, p.label, p.range, p.path, p.toggle, p.choices)
    }

    // the same for an Int, told and reported as a Double
    public static func size(_ key: String, _ group: String, _ label: String, _ range: ClosedRange<Double>, _ path: WritableKeyPath<D, Int>) -> Self {
        Self(key, group, label, range, count: path)
    }

    public static func toggle(_ key: String, _ group: String, _ label: String, _ path: WritableKeyPath<D, Int>) -> Self {
        Self(key, group, label, 0...1, count: path, toggle: true)
    }

    public static func choice(_ key: String, _ group: String, _ label: String, _ choices: [Double], _ path: WritableKeyPath<D, Int>) -> Self {
        Self(key, group, label, choices.first!...choices.last!, count: path, choices: choices)
    }

    private init(_ key: String, _ group: String, _ label: String, _ range: ClosedRange<Double>, count: WritableKeyPath<D, Int>, toggle: Bool = false, choices: [Double]? = nil) {
        written = count
        isWhole = true
        (self.key, self.group, self.label, self.range, path, self.toggle, self.choices) = (key, group, label, range, count.appending(path: \.asNumber), toggle, choices)
    }
}

extension Int {
    fileprivate var asNumber: Double {
        get { Double(self) }
        set { self = Int(newValue.rounded()) }
    }
}

extension Hashable {
    fileprivate subscript(placeIn cases: [Self]) -> Double {
        get { Double(cases.firstIndex(of: self) ?? 0) }
        set { self = cases[Int(newValue)] }
    }
}

extension Bool {
    fileprivate var asNumber: Double {
        get { self ? 1 : 0 }
        set { self = newValue != 0 }
    }
}

// a value in a sizes file: a number, true or false for a switch, or the name of an enum's case
private struct SizeValue: Decodable {
    let number: Double
    var name: String? = nil
    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let name = try? value.decode(String.self) {
            (self.name, number) = (name, .nan)
            return
        }
        number = try (try? value.decode(Bool.self)).map { $0 ? 1 : 0 } ?? value.decode(Double.self)
    }
}

// a row in the viewer's layer list
public struct Layer: Codable, Sendable {
    public let label: String
    public let color: Int
    public let printed, visible: Bool
    public let file, find: String?  // where its code is: a file and text in it
}

// a camera button, looking from the direction towards the model
public struct View: Codable, Sendable {
    public let label: String
    public let direction: [Double]
}

extension Design {
    // checks the limits, except for defaults written in the code
    public init(overrides file: URL, on base: Self = Self(), checked: Bool = true) throws {
        let values = try JSONDecoder().decode([String: SizeValue].self, from: Data(contentsOf: file))
        let numbers = try Dictionary(uniqueKeysWithValues: values.map { key, value in
            guard let name = value.name else { return (key, value.number) }
            guard let p = Self.parameters.first(where: { $0.key == key }) else { throw BuildError("\(file.lastPathComponent), unknown size \(key)") }
            guard let names = p.names else { throw BuildError("\(p.group), \(p.label): \"\(name)\" is not a number") }
            guard let place = names.firstIndex(of: name) else { throw BuildError("\(p.group), \(p.label): \(name) is not one of \(names.joined(separator: ", "))") }
            return (key, Double(place))
        })
        try self.init(values: numbers, on: base, checked: checked, from: file.lastPathComponent)
    }

    public init(values: [String: Double], on base: Self = Self(), checked: Bool = true, from source: String = "sizes") throws {
        self = base
        let known = Self.parameters, written = Self()
        for (key, value) in values {
            guard let p = known.first(where: { $0.key == key }) else { throw BuildError("\(source), unknown size \(key)") }
            // a size as the code writes it is the model's own, even outside its slider: the Mac app sends every size
            guard !checked || p.allows(value) || value == written[keyPath: p.path] else {
                if let choices = p.choices {
                    throw BuildError("\(p.group), \(p.label): \(value) is not one of \((p.names ?? choices.map { "\($0)" }).joined(separator: ", "))")
                }
                if p.toggle { throw BuildError("\(p.group), \(p.label): \(value) is not true or false, 1 or 0") }
                if p.isWhole, p.range.contains(value) { throw BuildError("\(p.group), \(p.label): \(value) is not a whole number") }
                throw BuildError("\(p.group), \(p.label): \(value) is outside \(p.range.lowerBound) to \(p.range.upperBound)\(p.isWhole ? "" : " mm")")
            }
            self[keyPath: p.path] = value
        }
    }

    // the struct and property a size is written in, for example ("Lid", "height") for \.lid.height
    static func place(of path: PartialKeyPath<Self>) -> (owner: String, field: String) {
        let text = String(describing: path)
        let prefix = "\\\(String(describing: Self.self))."
        let names = (text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text).split(separator: ".").map(String.init)
        var (value, owner): (Any, String) = (Self(), String(describing: Self.self))
        for name in names.dropLast() {
            guard let child = Mirror(reflecting: value).children.first(where: { $0.label == name }) else { break }
            value = child.value
            owner = String(describing: type(of: value))
        }
        return (owner, names.last ?? "")
    }
}
