import Foundation
import Testing
@testable import Code2CADCore

// what is worked out around Gmsh and CalculiX, on a bar cut into tetrahedra here, and with the programs when they are installed
@Suite struct SimulationTests {
    // a box of nx × ny × nz cubes, each cut into 6 tetrahedra, as Gmsh would write it with the box's six sides as faces 1 to 6
    private func mesh(_ size: V3, _ nx: Int, _ ny: Int, _ nz: Int) throws -> SimulationMesh {
        var points: [[Int]: Int] = [:], list: [V3] = []
        func point(_ i: [Int]) -> Int {  // in half steps, so that the middles have whole numbers too
            if let n = points[i] { return n }
            points[i] = list.count
            list.append(V3(size.x * Double(i[0]) / Double(2 * nx), size.y * Double(i[1]) / Double(2 * ny), size.z * Double(i[2]) / Double(2 * nz)))
            return list.count - 1
        }
        var elements: [String] = []
        func write(_ type: Int, _ face: Int, _ corners: [[Int]], _ edges: [(Int, Int)]) {
            let middles = edges.map { a, b in (0..<3).map { (corners[a][$0] + corners[b][$0]) / 2 } }
            elements.append("\(elements.count + 1) \(type) 2 0 \(face) " + (corners + middles).map { String(point($0) + 1) }.joined(separator: " "))
        }
        for x in 0..<nx { for y in 0..<ny { for z in 0..<nz {
            for order in [[0, 1, 2], [1, 2, 0], [2, 0, 1], [0, 2, 1], [2, 1, 0], [1, 0, 2]] {
                var at = [2 * x, 2 * y, 2 * z], corners = [at]
                for axis in order { at[axis] += 2; corners.append(at) }
                if [[0, 2, 1], [2, 1, 0], [1, 0, 2]].contains(order) { corners.swapAt(1, 2) }  // the right way out
                write(11, 1, corners, [(0, 1), (1, 2), (2, 0), (3, 0), (3, 2), (3, 1)])
                for side in [[0, 1, 2], [0, 1, 3], [0, 2, 3], [1, 2, 3]] {
                    let c = side.map { corners[$0] }
                    for (axis, end) in [2 * nx, 2 * ny, 2 * nz].enumerated() {
                        if c.allSatisfy({ $0[axis] == 0 }) { write(9, 2 * axis + 1, c, [(0, 1), (1, 2), (2, 0)]) }
                        if c.allSatisfy({ $0[axis] == end }) { write(9, 2 * axis + 2, c, [(0, 1), (1, 2), (2, 0)]) }
                    }
                }
            }
        } } }
        let nodes = list.enumerated().map { "\($0 + 1) \($1.x) \($1.y) \($1.z)" }
        return try SimulationMesh(Data("$MeshFormat\n2.2 0 8\n$EndMeshFormat\n$Nodes\n\(nodes.count)\n\(nodes.joined(separator: "\n"))\n$EndNodes\n$Elements\n\(elements.count)\n\(elements.joined(separator: "\n"))\n$EndElements\n".utf8))
    }

    private let bar = [[0.0, 0, 0], [100.0, 10, 4]]
    private func place(_ point: [Double], _ normal: [Double], radius: Double? = nil, box: [[Double]]? = nil, area: Double? = nil) -> SimulationPlace {
        SimulationPlace(point: point, normal: normal, box: box ?? bar, radius: radius, area: area)
    }
    private func problem(_ mesh: SimulationMesh, held: [SimulationPlace] = [], _ presses: [SimulationPress]) throws -> SimulationProblem {
        try SimulationProblem(mesh, test: SimulationTest(id: "a", name: "A", part: "bar", held: held, presses: presses), material: SimulationMaterial.presets[0], box: Box3(mesh.points))
    }

    @Test func theSurfaceIsClosedAndFacesOut() throws {
        let mesh = try mesh(V3(100, 10, 4), 10, 3, 2)
        #expect(mesh.elements.count == 360)
        #expect(abs(mesh.area(Array(mesh.skin.indices)) - 2 * (1000 + 400 + 40)) < 1e-6)
        let volume = mesh.skin.indices.reduce(0.0) { let t = mesh.triangle($1); return $0 + t.a.dot(t.b.cross(t.c)) / 6 }
        #expect(abs(volume - 4000) < 1e-6)
        #expect(Set(mesh.faces) == Set(1...6))
    }

    @Test func aPlaceIsFoundAgain() throws {
        let mesh = try mesh(V3(100, 10, 4), 20, 4, 2), box = Box3(mesh.points)
        func face(_ p: SimulationPlace) -> Int? { mesh.find(p, box: box).map { mesh.faces[$0[0]] } }
        #expect(face(place([50, 5, 4], [0, 0, 1])) == 6)
        #expect(face(place([50, 5, 0], [0, 0, -1])) == 5)
        // clicked when the bar was 80 long and 2 thick
        #expect(face(place([80, 5, 1], [1, 0, 0], box: [[0, 0, 0], [80, 10, 2]])) == 2)
        #expect(face(place([40, 5, 2], [0, 0, 1], box: [[0, 0, 0], [80, 10, 2]])) == 6)
        // nothing there faces that way, or the face is another size by far
        #expect(face(place([50, 5, 10], [0, 0, 1])) == nil)
        #expect(face(place([50, 5, 4], [0, 0, 1], area: 1000)) == 6)
        #expect(face(place([50, 5, 4], [0, 0, 1], area: 100)) == nil)
        // a spot keeps to its side of the wall
        let spot = try #require(mesh.find(place([50, 5, 4], [0, 0, 1], radius: 6), box: box))
        #expect(spot.count > 1 && spot.allSatisfy { mesh.faces[$0] == 6 })
    }

    @Test func aPinchBalancesAndOnePressDoesNot() throws {
        let mesh = try mesh(V3(100, 10, 4), 20, 4, 2)
        let top = place([50, 5, 4], [0, 0, 1], radius: 3), under = place([52, 5, 0], [0, 0, -1], radius: 3)
        let pinch = try problem(mesh, [SimulationPress(at: top, opposite: under, force: 500)])
        #expect(pinch.balanced && pinch.presses.count == 2 && pinch.fixed.count == 3)
        #expect(Set(pinch.fixed.map(\.point)).count == 3)
        #expect((pinch.presses[0].force + pinch.presses[1].force).length < 1e-9)
        #expect(pinch.presses[0].force.z < -300)
        #expect(throws: SimulationError.self) { try problem(mesh, [SimulationPress(at: top, force: 500)]) }
        let pressed = try problem(mesh, held: [place([0, 5, 2], [-1, 0, 0])], [SimulationPress(at: top, force: 500)])
        #expect(pressed.presses[0].force == V3(0, 0, -500))
        #expect(abs(pressed.presses[0].shares.values.reduce(0, +) - 1) < 1e-9)
        do {
            _ = try problem(mesh, held: [place([0, 5, 60], [0, 1, 0])], [SimulationPress(at: top, force: 1)])
            Issue.record("found a face that isn't there")
        } catch let error as SimulationError { #expect(error.unclear == ["held 0"]) }
    }

    @Test func shiftingAndTurningIsNoBending() throws {
        let mesh = try mesh(V3(100, 10, 4), 4, 2, 1)
        let pinch = try problem(mesh, [SimulationPress(at: place([50, 5, 4], [0, 0, 1], radius: 3), opposite: place([50, 5, 0], [0, 0, -1], radius: 3), force: 1)])
        let turned = mesh.points.map { V3(1, 2, 3) + V3(0.01, -0.02, 0.03).cross($0) }
        #expect(pinch.withoutDrift(turned).allSatisfy { $0.length < 1e-9 })
    }

    @Test func theRoomLeftIsMeasuredTheWayItMoves() throws {
        let mesh = try mesh(V3(100, 10, 4), 20, 4, 2)
        let press = [SimulationPress(at: place([50, 5, 4], [0, 0, 1], radius: 3), force: 1)]
        let held = [place([0, 5, 2], [-1, 0, 0])]
        let solved = (moves: mesh.points.map { V3(0, 0, -0.03 * $0.x) }, stress: mesh.points.map { _ in 1.0 })  // 3 mm at the end
        func result(_ z: Double, clear: String? = "inside", limit: Double? = nil, stress: Double = 1) throws -> SimulationResult {
            let below = Triangle(a: V3(-500, -500, z), b: V3(500, -500, z), c: V3(0, 900, z))
            let test = SimulationTest(id: "a", name: "A", part: "bar", held: held, presses: press, limit: limit, clear: clear)
            return try problem(mesh, held: held, press).result((solved.moves, solved.stress.map { _ in stress }), test: test, others: ["inside": [below]])
        }
        #expect(abs((try result(-5).room?.left ?? 0) - 2) < 1e-9)
        #expect(try result(-5).passed == true)
        #expect(try result(-2).passed == false)
        #expect(try result(20).room?.left == nil)  // it moves away from it
        #expect(try result(-5, limit: 2.9).passed == false)
        #expect(try result(-5, stress: 100).passed == nil)  // it would have cracked by then
        #expect(try result(-5, clear: nil).passed == nil)
    }

    @Test func calculixColumnsWithoutSpaces() throws {
        let mesh = try mesh(V3(1, 1, 1), 1, 1, 1)
        let p = try problem(mesh, held: [place([0.5, 0.5, 0], [0, 0, -1], box: [[0, 0, 0], [1, 1, 1]])], [SimulationPress(at: place([0.5, 0.5, 1], [0, 0, 1], box: [[0, 0, 0], [1, 1, 1]]), force: 1)])
        let text = """
             1PSTEP
         -4  DISP        4    1
         -5  D1          1    2    1    0
         -1         2-1.00000E+00-2.00000E+00 3.00000E+00
         -3
         -4  STRESS      6    1
         -1         2 1.00000E+01 0.00000E+00 0.00000E+00-0.00000E+00 0.00000E+00 0.00000E+00
         -3
         9999

        """
        let read = try p.read(Data(text.utf8))
        #expect(read.moves[1] == V3(-1, -2, 3))
        #expect(read.stress[1] == 10)
        #expect(throws: SimulationError.self) { try p.read(Data("nothing\n".utf8)) }
        #expect(p.input().split(separator: "\n").allSatisfy { $0.split(separator: ",").allSatisfy { $0.count <= 20 } || !$0.contains(".") })
    }

    @Test func theFileKeepsItsTestsAndIsNeverWrittenOver() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try SimulationFile.load(folder) == SimulationFile())
        let file = SimulationFile(materials: ["bar": SimulationMaterial.presets[1]], tests: [SimulationTest(id: "a", name: "Pinch", part: "bar", held: [], presses: [SimulationPress(at: place([1, 2.1234, 3], [0, 0, 1], radius: 3), force: 500)], clear: "inside")])
        try file.save(folder)
        #expect(try SimulationFile.load(folder) == file)
        try "{ not json".write(to: SimulationFile.file(in: folder), atomically: true, encoding: .utf8)
        #expect(throws: ConfigError.self) { try SimulationFile.load(folder) }
    }

    // CalculiX against the formula for a bar held at one end, F·L³ / 3·E·I
    @Test(.enabled(if: SimulationTools.find().ccx != nil)) func aBarBendsAsTheFormulaSays() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let mesh = try mesh(V3(100, 10, 4), 25, 4, 2)
        let p = try problem(mesh, held: [place([0, 5, 2], [-1, 0, 0])], [SimulationPress(at: place([100, 5, 2], [1, 0, 0]), force: 10, direction: [0, 0, -1])])
        try p.input().write(to: folder.appendingPathComponent("bar.inp"), atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: SimulationTools.find().ccx!)
        process.arguments = ["bar"]
        process.currentDirectoryURL = folder
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let moved = try p.read(Data(contentsOf: folder.appendingPathComponent("bar.frd"))).moves.map(\.length).max() ?? 0
        let formula = 10 * 1e6 / (3 * p.material.stiffness * 10 * 64 / 12.0)
        #expect(abs(moved - formula) < 0.04 * formula)
    }

    @Test func aLightMeshIsAsFineWhereItIsPressed() {
        let spots = [(point: V3(0, 0, 0), radius: 3.0)]
        let full = gmshScript(step: "a.step", size: 2.4, spots: spots), light = gmshScript(step: "a.step", size: 2.4, light: true, spots: spots)
        #expect(full.contains("Mesh.MeshSizeFromCurvature = 16;") && light.contains("Mesh.MeshSizeFromCurvature = 8;"))
        #expect([full, light].allSatisfy { $0.contains("Mesh.MeshSizeMax = 2.4;") && $0.contains("Field[1].VIn = 1.2;") })
    }
}
