import Foundation
import OCCTSwift
import Testing
@testable import StudioServer
@testable import StudioCore

// a lid that goes 0.5 mm into its base, a pin 0.3 mm from it and a board that sits on it
private struct Stack: Design {
    static var parameters: [Parameter<Stack>] { [] }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly {
        func box(_ at: SIMD3<Double>, _ size: SIMD3<Double>) throws -> Shape { try #require(Shape.box(origin: at, width: size.x, height: size.y, depth: size.z)) }
        return Assembly(parts: [("base", try box([0, 0, 0], [20, 20, 5])), ("lid", try box([0, 0, 4.5], [20, 10, 3])), ("pin", try box([20.3, 0, 0], [2, 2, 5]))],
                        references: [("board", try box([0, 12, 5], [10, 5, 1])), ("chip", try box([1, 13, 5.5], [2, 2, 3]))],
                        clashes: [("board / chip", try box([0, 12, 5], [10, 5, 1]), try box([1, 13, 5.5], [2, 2, 3]))], notes: [], info: [], anchors: nil)
    }
}

@Suite struct QuickCheckTests {
    private func built(quick: Bool, config json: String = "{}", requirements: [RequirementMark] = []) throws -> (URL, StudioServer.Report) {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-quick-\(UUID().uuidString)")
        return (out, try build(Stack(), config: try JSONDecoder().decode(Config.self, from: Data(json.utf8)), requirements: requirements, into: out, draft: false, quick: quick))
    }

    private func pairs(_ report: StudioServer.Report) throws -> [String: String] {
        Dictionary(try #require(report.clearance).fits.map { ("\($0.a) / \($0.b)", $0.kind) }, uniquingKeysWith: { a, _ in a })
    }

    @Test func itFindsWhatTheExactCheckFinds() throws {
        let (exactFolder, exact) = try built(quick: false), (quickFolder, quick) = try built(quick: true)
        defer { for folder in [exactFolder, quickFolder] { try? FileManager.default.removeItem(at: folder) } }
        #expect(try pairs(quick) == pairs(exact))
        #expect(try pairs(quick) == ["base / lid": "overlap", "base / pin": "gap", "lid / pin": "gap", "base / board": "touch", "base / chip": "gap", "board / chip": "overlap"])
        #expect(exact.clearance?.quick == nil && quick.clearance?.quick == true)
        let fits = try #require(quick.clearance?.fits)
        #expect(fits.first { $0.a == "base" && $0.b == "lid" }?.depth.map { abs($0 - 0.5) < 1e-4 } == true)
        #expect(fits.first { $0.a == "base" && $0.b == "pin" }.map { abs($0.distance - 0.3) < 1e-4 } == true)
        #expect(quick.problems.sorted() == ["overlap base / lid: 0.50 mm deep", "overlap board / chip: 0.50 mm deep"])
        #expect(FileManager.default.fileExists(atPath: quickFolder.appendingPathComponent("assembly.step").path))
    }

    @Test func itFollowsTheSameRules() throws {
        let json = #"{"clearance": {"gap": 0.4, "strict": true, "pressed": ["lid / base"], "touching": ["board"], "skip": ["lid / pin"]}}"#
        let (exactFolder, exact) = try built(quick: false, config: json), (quickFolder, quick) = try built(quick: true, config: json)
        defer { for folder in [exactFolder, quickFolder] { try? FileManager.default.removeItem(at: folder) } }
        #expect(try pairs(quick) == pairs(exact))
        #expect(quick.clearance?.fits.filter(\.expected).map(\.b).sorted() == exact.clearance?.fits.filter(\.expected).map(\.b).sorted())
        #expect(quick.problems.contains("gap base / pin: 0.30 mm, keep 0.40 mm"))
        #expect(!quick.problems.contains { $0.contains("lid") })
    }

    // the lid is 3 mm thick, the pin 0.3 mm from the base and further from the board
    @Test func requirementsAreMeasuredOnTheMeshes() throws {
        let marks = scanSizes(["Model.swift": """
            // requirement: wall(lid)
            let thin = 2.5
            // requirement: wall(lid)
            let thick = 3.5
            // requirement: gap(base / pin)
            let near = 0.2
            // requirement: gap(base / pin)
            let far = 0.5
            // requirement: gap(base / pin)
            let same = 0.29
            // requirement: gap(base / lid)
            let inside = 0.1
            // requirement: gap(pin / board)
            let away = 5.0
            // requirement: gap(base / lid)
            let speck = 0.01
            // requirement: gap(base / board)
            let touching = 0.02
            // requirement: gap(nothing / base)
            let missing = 1.0
            """]).requirements
        let (exactFolder, exact) = try built(quick: false, requirements: marks), (quickFolder, quick) = try built(quick: true, requirements: marks)
        defer { for folder in [exactFolder, quickFolder] { try? FileManager.default.removeItem(at: folder) } }
        let (full, fast) = (try #require(exact.requirements), try #require(quick.requirements))
        #expect(full.map(\.status) == ["met", "failed", "met", "failed", "met", "failed", "met", "failed", "failed", "failed"])
        #expect(fast.map(\.status) == full.map(\.status))
        for (a, b) in zip(full, fast) { #expect(a.measured == nil && b.measured == nil || abs((a.measured ?? -1) - (b.measured ?? -1)) < 1e-4, "\(a.label): \(a.measured ?? -1), \(b.measured ?? -1)") }
        // meshes of round parts are off by up to their deflection, so near its limit a gap is measured on the faces there
        let mesh = { (shape: Shape, deflection: Double) in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).stl")
            defer { try? FileManager.default.removeItem(at: file) }
            try Exporter.writeSTL(shape: shape, to: file, deflection: deflection)
            return BuiltMesh("part", file, deflection: deflection)
        }
        let pin = try #require(Shape.cylinder(at: .zero, direction: [0, 0, 1], radius: 5, height: 10)), ball = try #require(Shape.sphere(radius: 3)?.translated(by: [8.307, 0.4, 5.1]))
        let apart = try #require(pin.distance(to: ball)).distance, (a, b) = ((pin, try mesh(pin, 0.05)), (ball, try mesh(ball, 0.05)))
        for limit in [apart - 0.002, apart + 0.002] {
            let found = try #require(exactGap(a, b, limit: limit))
            #expect(abs(found.distance - apart) < 1e-4)
        }
        #expect(quick.problems.filter { $0.hasPrefix("requirement") } == exact.problems.filter { $0.hasPrefix("requirement") })
    }
}
