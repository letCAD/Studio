import Foundation

// The instant preview's shape code: the model's LetCAD tree, as the builder describes it without OpenCascade, made into
// a signed distance function per part. The browser draws it with WebGL (GLSL), the Mac app with Metal: the same
// functions, numbers and order, only the spelling differs.
//
// A part's numbers go in one array of vec4s, `U`, so its shader is compiled again only when the part changes shape
// (an operation more or less), not when a size changes. Parts made the same way get the same source.

// a node of the tree, as LetCAD's `PreviewNode.json` writes it
public final class PreviewNode: Decodable, @unchecked Sendable {
    public let op: String
    public var size, round, chamfer, z, m, box: [Double]?  // chamfer: upright, top and bottom edges, then 1 for an end whose corners are triangles
    public var r, h, r1, r2, length, width, degrees, scale, wall: Double?
    public var points: [Double]?  // x, y pairs; x, y, z for a cable
    public var sections: [[Double]]?  // a loft's outlines, one per height, written as `points`
    public var id: String?
    public var open: [String]?
    public var child, a, b: PreviewNode?
    public var children: [PreviewNode]?

    enum Keys: String, CodingKey { case op, size, round, chamfer, z, m, box, r, h, r1, r2, length, width, degrees, scale, wall, points, id, open, child, a, b, children }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        op = try c.decode(String.self, forKey: .op)
        func numbers(_ key: Keys) -> [Double]? { try? c.decodeIfPresent([Double].self, forKey: key) }
        func number(_ key: Keys) -> Double? { try? c.decodeIfPresent(Double.self, forKey: key) }
        (size, round, chamfer, z, m, box) = (numbers(.size), numbers(.round), numbers(.chamfer), numbers(.z), numbers(.m), numbers(.box))
        (r, h, r1, r2) = (number(.r), number(.h), number(.r1), number(.r2))
        (length, width, degrees, scale, wall) = (number(.length), number(.width), number(.degrees), number(.scale), number(.wall))
        if op == "loft" { sections = try? c.decodeIfPresent([[Double]].self, forKey: .points) } else { points = numbers(.points) }
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        open = try? c.decodeIfPresent([String].self, forKey: .open)
        child = try c.decodeIfPresent(PreviewNode.self, forKey: .child)
        a = try c.decodeIfPresent(PreviewNode.self, forKey: .a)
        b = try c.decodeIfPresent(PreviewNode.self, forKey: .b)
        children = try c.decodeIfPresent([PreviewNode].self, forKey: .children)
    }
}

// a part of the preview, as the builder answers /sketch
public struct PreviewPart: Decodable, Sendable {
    public let name: String
    public var ghost: Bool?  // not printed
    public var opaque: Bool?  // a raw shape somewhere in it: its mesh is shown instead
    public var color: Int?
    public var bounds: [Double]?  // lowest x, y, z, then highest
    public let node: PreviewNode
}

public struct PreviewTree: Decodable, Sendable {
    public var parts: [PreviewPart]?
    public var issues: [String]?  // what the preview shows differently from the exact model
    public var none: Bool?  // not written with LetCAD: there is no preview
    public var error: String?
    public var code: String?  // what it shows of the code: built, saved, typed or older, see Server's SketchPlan
}

public enum PreviewShader {
    public enum Dialect: Sendable { case glsl, metal }

    // the functions, ending with `float shape(vec3 p)`, and the numbers they read, a multiple of 4
    public struct Compiled: Codable, Sendable, Equatable {
        public let source: String
        public let numbers: [Float]
    }

    public static func compile(_ root: PreviewNode, for dialect: Dialect = .glsl) -> Compiled {
        var compiler = Compiler(metal: dialect == .metal)
        let main = compiler.node(root, identity)
        while compiler.numbers.count % 4 != 0 || compiler.numbers.isEmpty { compiler.numbers.append(0) }
        let shape = compiler.metal ? "float shape(float3 p, constant float4* U) { return \(main)(p, U); }" : "float shape(vec3 p) { return \(main)(p); }"
        return Compiled(source: compiler.functions.joined(separator: "\n") + "\n" + shape, numbers: compiler.numbers.map { Float($0).isFinite ? Float($0) : 0 })  // JSON has no infinity, and writing one stops the program
    }

    // MARK: - moves, as 3 rows of [rotation | translation]

    static let identity: [Double] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]

    static func compose(_ a: [Double], _ b: [Double]) -> [Double] {  // a after b
        var m = [Double](repeating: 0, count: 12)
        for i in 0..<3 {
            for j in 0..<3 { m[i * 4 + j] = a[i * 4] * b[j] + a[i * 4 + 1] * b[4 + j] + a[i * 4 + 2] * b[8 + j] }
            m[i * 4 + 3] = a[i * 4] * b[3] + a[i * 4 + 1] * b[7] + a[i * 4 + 2] * b[11] + a[i * 4 + 3]
        }
        return m
    }

    static func invert(_ m: [Double]) -> [Double] {  // a rotation's inverse is its transpose
        let r = [m[0], m[4], m[8], m[1], m[5], m[9], m[2], m[6], m[10]]
        let t = [m[3], m[7], m[11]]
        var out: [Double] = []
        for i in 0..<3 { out += [r[i * 3], r[i * 3 + 1], r[i * 3 + 2], -(r[i * 3] * t[0] + r[i * 3 + 1] * t[1] + r[i * 3 + 2] * t[2])] }
        return out
    }

    static let sides: [String: (axis: Int, sign: Int)] = ["top": (2, 1), "bottom": (2, -1), "back": (1, 1), "front": (1, -1), "right": (0, 1), "left": (0, -1)]

    // MARK: - the tree to code

    struct Compiler {
        let metal: Bool
        var numbers: [Double] = []
        var functions: [String] = []
        var shared: [String: String] = [:]
        var count = 0

        var vec2: String { metal ? "float2" : "vec2" }
        var vec3: String { metal ? "float3" : "vec3" }

        // a number in the array, read where it is
        mutating func num(_ v: Double) -> String {
            numbers.append(v.isFinite ? v : 0)
            let i = numbers.count - 1
            return "U[\(i >> 2)].\(Array("xyzw")[i & 3])"
        }

        // numbers from a whole vec4 on: where they start
        mutating func list(_ values: [Double]) -> Int {
            while numbers.count % 4 != 0 { numbers.append(0) }
            let k = numbers.count >> 2
            numbers += values
            while numbers.count % 4 != 0 { numbers.append(0) }
            return k
        }

        // a move takes three whole vec4s, so it reads as rows
        mutating func move(_ m: [Double], _ point: String = "p") -> String {
            while numbers.count % 4 != 0 { numbers.append(0) }
            let k = numbers.count >> 2
            numbers += m
            return metal ? "xf(U, \(k), \(point))" : "xf(\(k), \(point))"
        }

        // a call of another node's function, or of a library function that reads the numbers
        func call(_ name: String, _ point: String = "p") -> String { metal ? "\(name)(\(point), U)" : "\(name)(\(point))" }
        func reads(_ name: String, _ args: String) -> String { metal ? "\(name)(U, \(args))" : "\(name)(\(args))" }

        // the rectangle around outlines: lowest x and y, highest x and y
        static func around(_ outlines: [[Double]]) -> [Double] {
            let x = outlines.flatMap { o in o.enumerated().filter { $0.offset % 2 == 0 }.map(\.element) }
            let y = outlines.flatMap { o in o.enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
            return [x.min() ?? .infinity, y.min() ?? .infinity, x.max() ?? -.infinity, y.max() ?? -.infinity]
        }

        // An extrusion that turns and changes size on the way up: the point is turned and scaled back to the bottom, and measured
        // there. The distance is made shorter by how much the sides lean, so a ray can't step through
        mutating func twisted(_ points: [Double], _ n: PreviewNode, _ frame: [Double]) -> String {
            let height = n.h ?? 0, turn = (n.degrees ?? 0) * .pi / 180, scale = n.scale ?? 1
            let reach = stride(from: 0, to: points.count - 1, by: 2).map { hypot(points[$0], points[$0 + 1]) }.max() ?? 0
            let lean = hypot(reach * max(scale, 1) * turn, reach * (scale - 1)) / max(height, 1e-6)
            let wide = reach * max(scale, 1)
            let at = move(inverse(frame))
            let box = list([-wide, -wide, wide, wide]), low = num(0), high = num(height)
            let outline = list(points), h = num(height), a = num(turn), k = num(scale), shorter = num(1 / hypot(1, lean))
            return "\(vec3) q = \(at);\n  float far = \(reads("beyond", "q, \(box), \(low), \(high)"));\n"
                + "  if (far > 0.5) return far;\n"
                + "  float t = clamp(q.z / \(h), 0.0, 1.0), c = cos(\(a) * t), s = sin(\(a) * t), size = 1.0 + (\(k) - 1.0) * t;\n"
                + "  \(vec2) drawn = \(vec2)(q.x * c + q.y * s, q.y * c - q.x * s) / size;\n"
                + "  return extrude(\(reads("sdOutline", "drawn, \(outline), \(points.count / 2)")) * size, q.z, \(h), 0.0, 0.0) * \(shorter);"
        }

        // A block with a slanted face taken off each chamfered edge, written out here so both viewers have it. `side` is how far
        // the point is outside the block's sides, `corner` the same added up for the two sides at an upright edge
        mutating func chamfered(_ block: String, _ h: String, _ sizes: [Double], corner: String = "") -> String {
            guard sizes.count == 5 else { return "  return \(block);" }
            var code = "  float d = \(block), square = side;\n"
            if sizes[0] > 0 { code += "  side = max(side, (\(corner) + \(num(sizes[0]))) * 0.70710678);\n  d = max(d, side);\n" }
            for (size, triangle, up) in [(sizes[1], sizes[3], "q.z - \(h)"), (sizes[2], sizes[4], "-q.z")] where size > 0 {
                let back = num(size)
                code += "  d = max(d, (\(triangle > 0 ? "square" : "side") + \(up) + \(back)) * 0.70710678);\n"
                if triangle > 0 { code += "  d = max(d, (\(corner) + \(up) + 2.0 * \(back)) * 0.57735027);\n" }
            }
            return code + "  return d;"
        }

        // every node is a function of the point in the world, returning the distance to it
        mutating func node(_ n: PreviewNode, _ frame: [Double]) -> String {
            let name = "n\(count)"
            count += 1
            var body: String
            switch n.op {
            // an outline that can't be made has no points: there is nothing there
            case "extrude" where (n.points ?? []).count < 6, "revolve" where (n.points ?? []).count < 6, "loft" where n.sections?.contains { $0.count < 6 } ?? true:
                body = "return 1e5;"
            case "box":
                let s = n.size ?? [0, 0, 0], round = n.round ?? [0, 0, 0]
                let at = move(inverse(frame))
                let (w, d, h) = (num(s[0]), num(s[1]), num(s[2]))
                let (rv, rt, rb) = (num(round[0]), num(round[1]), num(round[2]))
                let block = "sdBox(\(n.chamfer == nil ? at : "q"), \(vec3)(\(w), \(d), \(h)), \(vec3)(\(rv), \(rt), \(rb)))"
                body = "return \(block);"
                if let chamfer = n.chamfer {
                    body = "\(vec3) q = \(at);\n  \(vec2) e = abs(q.xy) - \(vec2)(\(w), \(d)) * 0.5, c = e + \(rv);\n"
                        + "  float side = length(max(c, \(vec2)(0.0))) + min(max(c.x, c.y), 0.0) - \(rv);\n"
                        + chamfered(block, h, chamfer, corner: "e.x + e.y")
                }
            case "cylinder":
                let round = n.round ?? [0, 0, 0]
                let at = move(inverse(frame))
                let (r, h, rt, rb) = (num(n.r ?? 0), num(n.h ?? 0), num(round[1]), num(round[2]))
                let block = "sdCylinder(\(n.chamfer == nil ? at : "q"), \(r), \(h), \(rt), \(rb))"
                body = "return \(block);"
                if let chamfer = n.chamfer { body = "\(vec3) q = \(at);\n  float side = length(q.xy) - \(r);\n" + chamfered(block, h, chamfer) }
            case "cone":
                let at = move(inverse(frame))
                let (r1, r2, h) = (num(n.r1 ?? 0), num(n.r2 ?? 0), num(n.h ?? 0))
                body = "return sdCone(\(at), \(r1), \(r2), \(h));"
            case "sphere":
                let at = move(inverse(frame))
                body = "return length(\(at)) - \(num(n.r ?? 0));"
            case "slot":
                let at = move(inverse(frame))
                let (l, w, h) = (num(n.length ?? 0), num(n.width ?? 0), num(n.h ?? 0))
                body = "return sdSlot(\(at), \(l), \(w), \(h));"
            case "extrude":
                let points = n.points ?? []
                if n.degrees != nil || n.scale != nil { body = twisted(points, n, frame); break }
                let at = move(inverse(frame))
                let box = list(Self.around([points])), h = num(n.h ?? 0)
                let outline = list(points), h2 = num(n.h ?? 0)
                body = "\(vec3) q = \(at);\n  float far = \(reads("beyond", "q, \(box), 0.0, \(h)"));\n"
                    + "  return far > 0.5 ? far : extrude(\(reads("sdOutline", "q.xy, \(outline), \(points.count / 2)")), q.z, \(h2), 0.0, 0.0);"
            case "revolve":
                // the half section measured in the plane through the axis; a part turn is cut by a wedge
                let points = n.points ?? []
                let x = points.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
                let y = points.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
                let reach = x.map(abs).max() ?? -.infinity
                let a = min(n.degrees ?? 360, 360) * .pi / 180
                let at = move(inverse(frame))
                let box = list([-reach, -reach, reach, reach]), low = num(y.min() ?? .infinity), high = num(y.max() ?? -.infinity)
                let outline = list(points)
                body = "\(vec3) q = \(at);\n  float far = \(reads("beyond", "q, \(box), \(low), \(high)"));\n"
                    + "  if (far > 0.5) return far;\n"
                    + "  float d = \(reads("sdOutline", "\(vec2)(length(q.xy), q.z), \(outline), \(points.count / 2)"));\n"
                if a < 2 * .pi - 1e-6 {
                    let (c, s, wide) = (num(cos(a)), num(sin(a)), num(a > .pi ? 1 : 0))
                    body += "  return max(d, wedge(q.xy, \(c), \(s), \(wide)));"
                } else {
                    body += "  return d;"
                }
            case "loft":
                // the heights, then each outline; the distance is made shorter by how much the sides lean, so a ray can't step through
                let z = n.z ?? [], sections = n.sections ?? []
                let heights = list(z)
                let firsts = sections.map { list($0) }
                let first = firsts.first ?? 0
                let corners = (sections.first?.count ?? 0) / 2
                var lean = 0.0
                if sections.count == z.count {
                    for s in z.indices.dropFirst() {
                        for i in stride(from: 0, to: corners * 2, by: 2) {
                            let (p, q) = (sections[s - 1], sections[s])
                            lean = max(lean, hypot(q[i] - p[i], q[i + 1] - p[i + 1]) / max(z[s] - z[s - 1], 1e-6))
                        }
                    }
                }
                let at = move(inverse(frame))
                let box = list(Self.around(sections)), low = num(z.first ?? 0), high = num(z.last ?? 0)
                let shorter = num(1 / hypot(1, lean))
                body = "\(vec3) q = \(at);\n  float far = \(reads("beyond", "q, \(box), \(low), \(high)"));\n"
                    + "  return far > 0.5 ? far : \(reads("sdLoft", "q, \(heights), \(z.count), \(first), \(corners)")) * \(shorter);"
            case "cable":
                let flat = n.points ?? []
                var points: [Double] = []
                for i in stride(from: 0, to: flat.count - 2, by: 3) { points += [flat[i], flat[i + 1], flat[i + 2], 0] }
                let at = move(inverse(frame))
                let k = list(points)
                body = "return \(reads("sdCable", "\(at), \(k), \(points.count / 4), \(num(n.r ?? 0))"));"
            case "once":
                // one function however many parts are made from it, as long as it's in the same place
                let key = "\(n.id ?? "") \(frame.map { "\($0)" }.joined(separator: " "))"
                if shared[key] == nil, let child = n.child { shared[key] = node(child, frame) }
                body = shared[key].map { "return \(call($0));" } ?? "return 1e5;"
            case "opaque":
                let b = n.box ?? [0, 0, 0, 0, 0, 0]
                let m = PreviewShader.compose(frame, [1, 0, 0, (b[0] + b[3]) / 2, 0, 1, 0, (b[1] + b[4]) / 2, 0, 0, 1, b[2]])
                let at = move(inverse(m))
                let (w, d, h) = (num(b[3] - b[0]), num(b[4] - b[1]), num(b[5] - b[2]))
                body = "return sdBox(\(at), \(vec3)(\(w), \(d), \(h)), \(vec3)(0.0));"
            case "place":
                guard let child = n.child else { body = "return 1e5;"; break }
                return node(child, PreviewShader.compose(frame, n.m ?? PreviewShader.identity))
            case "union":
                let kids = (n.children ?? []).map { node($0, frame) }
                if kids.isEmpty {
                    body = "return 1e5;"
                } else {
                    body = "float d = \(call(kids[0]));\n" + kids.dropFirst().map { "  d = min(d, \(call($0)));\n" }.joined() + "  return d;"
                }
            case "subtract", "intersect":
                guard let na = n.a, let nb = n.b else { body = "return 1e5;"; break }
                let a = node(na, frame), b = node(nb, frame)
                // far from a, b can't matter
                body = "float d = \(call(a)); return d > 0.5 ? d : max(d, \(n.op == "subtract" ? "-" : "")\(call(b)));"
            case "shell":
                // the inside is the solid made smaller by the wall; on an open side it goes on out through that side,
                // taken as it is a little inside, where the walls are upright
                guard let inner = n.child else { body = "return 1e5;"; break }
                let child = node(inner, frame)
                let b = n.box ?? [0, 0, 0, 0, 0, 0]
                let lo = [b[0], b[1], b[2]], hi = [b[3], b[4], b[5]]
                let wall = n.wall ?? 0
                var clamp = ""
                for side in n.open ?? [] {
                    guard let (axis, sign) = PreviewShader.sides[side] else { continue }
                    let c = Array("xyz")[axis]
                    let middle = (lo[axis] + hi[axis]) / 2
                    if sign > 0 { clamp += "  q.\(c) = min(q.\(c), \(num(max(middle, hi[axis] - 1.5 * wall))));\n" }
                    else { clamp += "  q.\(c) = max(q.\(c), \(num(min(middle, lo[axis] + 1.5 * wall))));\n" }
                }
                let inside = clamp.isEmpty ? "p" : move(frame, "q")
                let local = clamp.isEmpty ? "" : "  \(vec3) q = \(move(inverse(frame)));\n\(clamp)"
                body = "float d = \(call(child));\n" + local + "  return max(d, -(\(call(child, inside)) + \(num(wall))));"
            default:
                body = "return 1e5;"
            }
            functions.append(metal ? "float \(name)(float3 p, constant float4* U) {\n  \(body)\n}" : "float \(name)(vec3 p) {\n  \(body)\n}")
            return name
        }

        private func inverse(_ m: [Double]) -> [Double] { PreviewShader.invert(m) }
    }
}
