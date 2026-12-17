import Foundation
import OCCTSwift

typealias Point = SIMD3<Double>

let xDir = Point(1, 0, 0)
let yDir = Point(0, 1, 0)
let zDir = Point(0, 0, 1)

struct BuildError: Error, CustomStringConvertible {
    let description: String
    init(_ step: String) { description = "Stopped at: \(step)" }
}

// names the step that failed, so the viewer can show it
func need<T>(_ value: T?, _ step: String) throws -> T {
    guard let value else { throw BuildError(step) }
    return value
}

func length(_ v: Point) -> Double { (v * v).sum().squareRoot() }

func mm(_ v: Double) -> String { String(format: "%.2f", v) }

func cylinder(_ a: Point, _ b: Point, _ r: Double) throws -> Shape {
    try need(Shape.cylinder(at: a, direction: b - a, radius: r, height: length(b - a)), "cylinder")
}

func cone(_ a: Point, _ b: Point, _ ra: Double, _ rb: Double) throws -> Shape {
    try need(Shape.cone(at: a, direction: b - a, bottomRadius: ra, topRadius: rb, height: length(b - a)), "cone")
}

func box(_ a: Point, _ b: Point) throws -> Shape {
    try need(Shape.box(origin: a, width: b.x - a.x, height: b.y - a.y, depth: b.z - a.z), "box")
}

// turns a closed (radius, distance) outline around an axis along Y
func revolve(_ outline: [(Double, Double)], around origin: Point) throws -> Shape {
    let wire = try need(Wire.polygon3D(outline.map { origin + xDir * $0.0 + yDir * $0.1 }), "revolve outline")
    // revolving the wire itself gives a hollow surface, so fill it first
    let face = try need(Shape.face(from: wire), "revolve face")
    let solid = try need(face.revolved(axisOrigin: origin, axisDirection: yDir), "revolve")
    return try need(solid.orientedForward(), "revolve orientation")
}

// flat outline at origin, u along X and v along normal x X, pushed along normal
func extrude(_ outline: [(Double, Double)], at origin: Point, along normal: Point, by depth: Double) throws -> Shape {
    let v = Point(0, normal.z, -normal.y)
    let wire = try need(Wire.polygon3D(outline.map { origin + xDir * $0.0 + v * $0.1 }), "outline")
    return try need(Shape.extrude(profile: wire, direction: normal, length: depth), "extrude")
}

// removes the seam lines a join leaves on flat faces, rounding across them breaks the solid
func merge(_ shape: Shape) throws -> Shape {
    try need(shape.unified(), "merging faces")
}

// each tool must remove something, a cut that misses is a mistake
func cut(_ body: Shape, _ tools: [Shape], _ step: String) throws -> Shape {
    var result = body
    var before = try need(body.volume, "\(step) volume")  // measuring is slow, so once per cut
    for (i, tool) in tools.enumerated() {
        let next = try need(result - tool, "\(step) \(i + 1)")
        guard let after = next.volume, after < before - 0.01 else { throw BuildError("\(step) \(i + 1) removed nothing") }
        (result, before) = (next, after)
    }
    return result
}

func join(_ a: Shape, _ b: Shape, _ step: String) throws -> Shape {
    let result = try need(a + b, step)
    guard let before = a.volume, let after = result.volume, after > before + 0.01 else {
        throw BuildError("\(step) added nothing")
    }
    return result
}

// edges whose whole length passes the test
func edges(_ shape: Shape, where test: (Point) -> Bool) -> [Edge] {
    shape.edges().filter { edge in
        let points = edge.points(count: 9)
        return !points.isEmpty && points.allSatisfy(test)
    }
}

// tries smaller radii before giving up
func fillet(_ shape: Shape, _ edges: [Edge], _ radius: Double, _ name: String, _ notes: inout [String]) -> Shape {
    guard radius > 0.05 else { return shape }
    for scale in [1, 0.75, 0.5] where !edges.isEmpty {
        if let done = shape.filleted(edges: edges, radius: radius * scale), done.isValid, done.solidCount == 1 {
            if scale < 1 { notes.append("\(name) rounding reduced to \(radius * scale) mm") }
            return done
        }
    }
    notes.append("\(name) rounding failed (\(edges.count) edges)")
    return shape
}

// several radii in one go, one after the other fails where they meet
func round(_ shape: Shape, _ groups: [([Edge], Double)], _ name: String, _ notes: inout [String]) -> Shape {
    let wanted = groups.filter { $0.1 > 0.05 }
    for scale in [1, 0.75, 0.5] where !wanted.isEmpty {
        let list = wanted.flatMap { edges, radius in edges.map { (edgeIndex: $0.index, radius: radius * scale) } }
        guard let done = shape.blendedEdges(list), done.isValid, done.solidCount == 1 else { continue }
        if scale < 1 { notes.append("\(name) rounding reduced to \(Int(scale * 100))%") }
        return done
    }
    if !wanted.isEmpty { notes.append("\(name) rounding failed") }
    return shape
}

// round wire along the points, with the softest corners that give a clean solid
func tube(_ points: [Point], _ r: Double) throws -> Shape {
    for steps in [3, 2, 1, 0] {
        for reach in [1.6, 2, 1.2] {
            var path = [points[0]]
            for i in 1..<points.count - 1 {
                let (a, p, b) = (points[i - 1], points[i], points[i + 1])
                if steps == 0 { path.append(p); continue }
                let room = min(reach, length(a - p) * 0.45, length(b - p) * 0.45)
                let (from, to) = (p + (a - p) / length(a - p) * room, p + (b - p) / length(b - p) * room)
                for k in 0...steps {
                    let u = Double(k) / Double(steps)
                    path.append(from * (1 - u) * (1 - u) + p * 2 * u * (1 - u) + to * u * u)
                }
            }
            path.append(points[points.count - 1])
            let start = path[1] - path[0]
            let expected = .pi * r * r * zip(path, path.dropFirst()).map { length($1 - $0) }.reduce(0, +)
            guard let spine = Wire.path(path), let section = Wire.circle(origin: path[0], normal: start / length(start), radius: r),
                  let wire = Shape.pipeShell(spine: spine, profile: section, transition: .rightCorner)?.orientedForward(),
                  wire.isValid, wire.solidCount == 1, let volume = wire.volume, abs(volume / expected - 1) < 0.03 else { continue }
            return wire
        }
    }
    throw BuildError("wire")
}
