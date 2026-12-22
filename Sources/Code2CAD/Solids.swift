import LetCAD
import OCCTSwift

extension Assembly {
    // a model of letCAD solids only: every part it makes, each with the struct it's made by
    public init(_ root: some Solid, title: String, draft: Bool, only: Set<String>?) {
        let built = root.assembled().build(draft: draft, only: only)
        let more = root as? any LetCAD.Assembly
        self.init(parts: built.printed.map { ($0.name, $0.shape) }, references: built.ghosts.map { ($0.name, $0.shape) }, clashes: [],
                  notes: (more?.notes ?? []) + built.issues, info: more?.info ?? [], anchors: nil)
        if info.isEmpty, let size = Shape.compound(built.printed.map(\.shape)).flatMap(outside) {
            info = ["Outside \(mm(size.x)) x \(mm(size.y)) x \(mm(size.z)) mm"]
        }
        self.title = title
        owners = Dictionary(built.parts.map { ($0.name, $0.owner ?? "") }, uniquingKeysWith: { a, _ in a })
    }
}

// letCAD's size, the box that fits; a Shape's own is looser around curves
private func outside(_ solid: some Solid) -> SIMD3<Double>? { solid.size }
