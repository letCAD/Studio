import StudioCore

// what is shown beside the model, worked out in StudioCore as the Mac app does
struct ModelView: Encodable {
    struct Requirements: Encodable {
        let summary: String
        let details: [String: String]
    }
    let reads: [String: [String]]  // layer: the sizes its code reads
    let colors: ColorAssignment
    let places: [String: SizePlace]  // where each size's number is in the code
    let templates: [Template]  // the named versions of a solid in the code
    let requirements: Requirements

    init(_ report: Report?, _ code: ModelCode) {
        let texts = code.swiftTexts, all = report?.all ?? []
        let sizes = (report?.values ?? []).map { (key: $0.key, owner: $0.owner, field: $0.field) }
        let layers = (report?.layers ?? []).map { (label: $0.label, file: $0.file, find: $0.find) }
        let paints = Dictionary(all.compactMap { part in part.paint.map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a })
        reads = RelatedSizes.byLayer(texts: texts, layers: layers, sizes: sizes)
        colors = ColorAssignment(
            marks: code.latest.colors, parts: all.map { ($0.name, $0.color, $0.layer) }, layers: layers, sizes: sizes.map { ($0.key, $0.owner) }, paints: paints
        )
        let hunks = GitChanges(folder: code.project.sources).lines() ?? [:]
        places = SizePlaces.find(texts: texts, sizes: sizes, hunks: hunks.mapValues(\.hunks))
        let found = places
        templates = TemplateCode.find(in: texts, sizes: (report?.values ?? []).map {
            TemplateCode.Size(key: $0.key, owner: $0.owner, field: $0.field, min: $0.min, max: $0.max, choices: $0.choices, isWhole: $0.whole == true, cases: found[$0.key]?.cases)
        })
        requirements = Self.words(report?.requirements ?? [])
    }

    private static func words(_ requirements: [Report.Requirement]) -> Requirements {
        var details: [String: String] = [:]
        for r in requirements {
            let spots = r.spots.map { RequirementText.Spot(part: $0.part, other: $0.other, value: $0.value) }
            details[r.key] = RequirementText.detail(status: r.status, check: r.check, measured: r.measured, note: r.note, spots: spots)
        }
        return Requirements(summary: RequirementText.summary(requirements.map { ($0.status, $0.check) }), details: details)
    }
}
