import LetCAD
import OCCTSwift

extension Assembly {
    // a model of letCAD solids only: every part it makes, each with the struct it's made by
    public init(_ root: some Solid, title: String, draft: Bool, only: Set<String>?) {
        let built = root.assembled().build(draft: draft, only: only)
        let more = root as? any LetCAD.Assembly
        self.init(parts: built.printed.map { ($0.name, $0.shape) }, references: built.ghosts.map { ($0.name, $0.shape) }, clashes: [],
                  notes: (Self.isRest ? [] : more?.notes ?? []) + built.issues, info: Self.isRest ? [] : more?.info ?? [], anchors: nil)
        if info.isEmpty, !Self.isRest {
            saysOutside = true
            sayOutside(Shape.compound(built.printed.map(\.shape)).flatMap(outside))
        }
        self.title = title
        owners = Dictionary(built.parts.map { ($0.name, $0.owner ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    mutating func sayOutside(_ size: SIMD3<Double>?) { info = size.map { ["Outside \(mm($0.x)) x \(mm($0.y)) x \(mm($0.z)) mm"] } ?? [] }

    // with the parts that weren't made with these, all in the order given. nil when a name is missing or there twice
    func with(_ rest: Assembly, order: [String]) -> Assembly? {
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let names = (parts + references + rest.parts + rest.references).map(\.0)
        guard names.count == order.count, Set(names) == Set(order) else { return nil }
        var all = self
        all.parts = (parts + rest.parts).sorted { place[$0.0]! < place[$1.0]! }
        all.references = (references + rest.references).sorted { place[$0.0]! < place[$1.0]! }
        all.notes += rest.notes
        all.owners = owners.map { $0.merging(rest.owners ?? [:]) { a, _ in a } }
        if saysOutside { all.sayOutside(Shape.compound(all.parts.map(\.1)).flatMap(outside)) }
        return all
    }
}

// letCAD's size, the box that fits; a Shape's own is looser around curves
private func outside(_ solid: some Solid) -> SIMD3<Double>? { solid.size }
