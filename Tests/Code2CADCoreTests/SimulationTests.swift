import Foundation
import Testing
@testable import Code2CADCore

// what is worked out around Gmsh and CalculiX, on a bar cut into tetrahedra here, and with the programs when they are installed
@Suite struct SimulationTests {
    // a box of nx × ny × nz cubes, each cut into 6 tetrahedra, as Gmsh would write it with the box's six sides as faces 1 to 6.
    // Without the cubes that are cut away, whose sides are faces 7 to 9
    private func mesh(_ size: V3, _ nx: Int, _ ny: Int, _ nz: Int, cut: ([Int]) -> Bool = { _ in false }) throws -> SimulationMesh {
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
        for x in 0..<nx { for y in 0..<ny { for z in 0..<nz where !cut([x, y, z]) {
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
                        let here = [x, y, z][axis]
                        if let side = [2 * here, 2 * here + 2].first(where: { at in c.allSatisfy { $0[axis] == at } }) {
                            var next = [x, y, z]
                            next[axis] += side == 2 * here ? -1 : 1
                            if cut(next) { write(9, 7 + axis, c, [(0, 1), (1, 2), (2, 0)]) }
                        }
                    }
                }
            }
        } } }
        let nodes = list.enumerated().map { "\($0 + 1) \($1.x) \($1.y) \($1.z)" }
        return try SimulationMesh(Data("$MeshFormat\n2.2 0 8\n$EndMeshFormat\n$Nodes\n\(nodes.count)\n\(nodes.joined(separator: "\n"))\n$EndNodes\n$Elements\n\(elements.count)\n\(elements.joined(separator: "\n"))\n$EndElements\n".utf8))
    }

    private let nylon = SimulationMaterial("Nylon", stiffness: 1650, strength: 45, poisson: 0.4)
    private let bar = [[0.0, 0, 0], [100.0, 10, 4]]
    private func place(_ point: [Double], _ normal: [Double], radius: Double? = nil, box: [[Double]]? = nil, area: Double? = nil) -> SimulationPlace {
        SimulationPlace(point: point, normal: normal, box: box ?? bar, radius: radius, area: area)
    }
    private func problem(_ mesh: SimulationMesh, held: [SimulationPlace] = [], _ presses: [SimulationPress]) throws -> SimulationProblem {
        try SimulationProblem(mesh, test: SimulationTest(id: "a", name: "A", part: "bar", held: held, presses: presses), material: nylon, box: Box3(mesh.points))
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
        let file = SimulationFile(materials: ["bar": nylon], tests: [SimulationTest(id: "a", name: "Pinch", part: "bar", held: [], presses: [SimulationPress(at: place([1, 2.1234, 3], [0, 0, 1], radius: 3), force: 500)], clear: "inside")])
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

    // two bars, one under the other, the upper one held at an end and pressed in the middle
    private func pair(gap: Double, stiffness: Double = 200_000, glued: Bool = false, force: Double = 10) throws -> SimulationGroup {
        let upper = try mesh(V3(100, 10, 4), 25, 4, 2), press = SimulationPress(at: place([50, 5, 4], [0, 0, 1], radius: 3), opposite: nil, force: force)
        var lower = try mesh(V3(60, 10, 4), 15, 4, 2)
        lower.points = lower.points.map { $0 + V3(20, 0, -4 - gap) }
        func body(_ name: String, _ mesh: SimulationMesh, _ material: SimulationMaterial) -> SimulationBody {
            SimulationBody(name: name, mesh: mesh, material: material, shape: TriangleGrid(mesh.skin.indices.map(mesh.triangle)), glued: glued)
        }
        var group = SimulationGroup(try problem(upper, held: [place([0, 5, 2], [-1, 0, 0])], [press]), body("bar", upper, nylon), size: 2)
        group.add(body("under", lower, SimulationMaterial("Hard", stiffness: stiffness, strength: nil, poisson: 0.3)), reach: 1)
        return group
    }

    @Test func partsAreLinkedAcrossTheirGap() throws {
        let group = try pair(gap: 0.3)
        // all of the upper one's middles above the lower one, and nothing on its sides
        #expect(!group.links.isEmpty && group.links.allSatisfy { abs($0.gap - 0.3) < 1e-9 && $0.way.dot(V3(0, 0, -1)) > 0.999 && !$0.glued })
        let points = group.bodies.flatMap(\.mesh.points)
        for link in group.links {
            #expect(abs(link.others.reduce(0) { $0 + $1.share } - 1) < 1e-9)
            let at = link.others.reduce(V3.zero) { $0 + points[$1.point] * $1.share }
            #expect((at - points[link.point] - V3(0, 0, -0.3)).length < 1e-9)
        }
        // moved down by 0.5 it is 0.2 into the other
        var moves = [V3](repeating: .zero, count: group.count)
        for n in 0..<group.bodies[1].start { moves[n] = V3(0, 0, -0.5) }
        #expect(group.links.allSatisfy { abs($0.depth(moves) - 0.2) < 1e-9 })
        #expect(try pair(gap: 2).links.isEmpty)  // further than was asked for
        #expect(try pair(gap: 0.3, glued: true).links.isEmpty && !pair(gap: 0.1, glued: true).links.isEmpty)
    }

    @Test func springsHaveAPointInTheirStiffness() throws {
        let group = try pair(gap: 0.3, force: 600)
        let lines = group.input(closed: group.links.map { _ in true }).components(separatedBy: "\n")
        let stiffness = lines.indices.filter { lines[$0].hasPrefix("*SPRING") }.map { lines[$0 + 2] }
        #expect(stiffness.contains("1.") && stiffness.allSatisfy { $0.contains(".") })
    }

    @Test func onlyWhatIsMovedIntoIsReached() throws {
        let group = try pair(gap: 0.3), bar = SimulationGroup(group.main, group.bodies[0], size: 2), shapes = ["under": group.bodies[1].shape]
        func down(_ mm: Double) -> [V3] { [V3](repeating: V3(0, 0, -mm), count: group.bodies[1].start) }
        #expect(bar.reached(shapes, down(0.2)).isEmpty)
        #expect(bar.reached(shapes, down(0.5)) == ["under"])
        #expect(bar.reached(shapes, down(-0.5)).isEmpty)  // it moves away
    }

    @Test func aPointOnATriangleIsSharedByItsPoints() {
        let t = Triangle(a: V3(0, 0, 0), b: V3(4, 0, 0), c: V3(0, 4, 0))
        #expect(zip(SimulationGroup.shares(of: V3(4, 0, 0), in: t), [0, 1, 0, 0, 0, 0]).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(zip(SimulationGroup.shares(of: V3(2, 2, 0), in: t), [0, 0, 0, 0, 1, 0]).allSatisfy { abs($0 - $1) < 1e-9 })
    }

    // with CalculiX itself: two halves glued over each other are far stiffer than one alone
    @Test(.enabled(if: SimulationTools.find().ccx != nil)) func gluedHalvesBendAsOne() throws {
        func solve(_ input: String, _ points: Int) throws -> [V3] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            try input.write(to: folder.appendingPathComponent("bar.inp"), atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: SimulationTools.find().ccx!)
            (process.arguments, process.currentDirectoryURL, process.standardOutput) = (["bar"], folder, FileHandle.nullDevice)
            try process.run()
            process.waitUntilExit()
            return try SimulationProblem.read(Data(contentsOf: folder.appendingPathComponent("bar.frd")), points: points).moves
        }
        let half = try mesh(V3(40, 10, 4), 20, 5, 2)
        var under = half
        under.points = under.points.map { $0 - V3(0, 0, 4) }
        let box = [[0.0, 0, 0], [40, 10, 4]], end = place([0, 5, 2], [-1, 0, 0], box: box), tip = place([40, 5, 2], [1, 0, 0], box: box)
        let press = SimulationPress(at: tip, force: 10, direction: [0, 0, -1])
        func most(_ glued: Bool) throws -> Double {
            func body(_ name: String, _ mesh: SimulationMesh) -> SimulationBody { SimulationBody(name: name, mesh: mesh, material: nylon, shape: TriangleGrid(mesh.skin.indices.map(mesh.triangle)), glued: glued) }
            var group = SimulationGroup(try problem(half, held: [end], [press]), body("a", half), size: 2)
            group.add(body("b", under), reach: 1)
            #expect(group.links.count == 325)  // each middle on the side they share
            return try solve(group.input(closed: group.links.map { _ in true }), group.count).prefix(half.points.count).map(\.length).max()!
        }
        let one = try problem(half, held: [end], [press]), alone = try solve(one.input(), half.points.count).map(\.length).max()!
        let glued = try most(true)
        #expect(glued < alone / 1.5)
    }

    @Test func anEvenStressHasNoErrorAndASuddenOneHas() throws {
        let mesh = try mesh(V3(10, 10, 10), 4, 4, 4), nu = nylon.poisson
        let even = mesh.points.map { V3($0.x, -nu * $0.y, -nu * $0.z) * 0.001 }  // pulled along x
        let calm = SimulationErrors(mesh, even[...], nylon)
        #expect(abs(calm.energy - nylon.stiffness * 1e-6 * 1000) < 1e-9)
        #expect(SimulationErrors.share([calm]) < 1e-6)
        // the same, and pushed in at one corner
        let pushed = zip(mesh.points, even).map { p, move in move + V3(0, 0, -0.01 * exp(-(p - V3(10, 10, 10)).length)) }
        let errors = SimulationErrors(mesh, pushed[...], nylon)
        #expect(SimulationErrors.share([errors]) > 0.05)

        // the next mesh has the pieces asked for, small at that corner
        let count = 3.0 * Double(mesh.elements.count)
        let sizes = SimulationMesh.sizes([(mesh, errors, 0.1, 10)], count: count)[0]
        func at(_ p: V3) -> Double { sizes[mesh.points.firstIndex { ($0 - p).length < 1e-9 }!] }
        #expect(at(V3(10, 10, 10)) < at(V3(0, 0, 0)) / 2)
        #expect(mesh.sizeView(sizes).components(separatedBy: "SS(").count == mesh.elements.count + 1)
    }

    @Test func onlyInsideCornersHaveNoEnd() throws {
        // an L: the upper half is cut away beyond the middle
        let mesh = try mesh(V3(20, 10, 20), 4, 2, 4) { $0[0] >= 2 && $0[0] < 4 && $0[2] >= 2 && $0[2] < 4 }
        #expect(mesh.isInsideCorner(V3(10, 5, 10), within: 0.5))
        #expect(!mesh.isInsideCorner(V3(20, 5, 10), within: 0.5))  // an outside one
        #expect(!mesh.isInsideCorner(V3(0, 5, 5), within: 0.5))  // a flat side
    }
}
