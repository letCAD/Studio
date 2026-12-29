import Foundation

typealias Point = SIMD3<Double>

// Solids drawn into pixels without a GPU, lit as in the viewer (see the lights in view/scene.js), on a transparent background
struct Picture {
    struct Solid {
        var corners: [SIMD3<Float>]  // three for each triangle
        var color: Int  // 0xRRGGBB
        var sharp: [[Double]] = [], smooth: [[Double]] = []  // the lines along its edges, x, y, z of each point
    }

    let width, height: Int
    private(set) var pixels: [UInt8]  // red, green, blue and alpha

    private static let fine = 3  // drawn this many times as large, then averaged

    // seen from that direction, as large as fits; nil when there is nothing to see
    init?(_ solids: [Solid], from direction: Point, width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        var low = Point(repeating: .infinity), high = -low
        for solid in solids { for corner in solid.corners { low = pointwiseMin(low, Point(corner)); high = pointwiseMax(high, Point(corner)) } }
        let size = length(high - low)
        guard size.isFinite, size > 0 else { return nil }

        // the viewer's camera: twice the model's size away, z up
        let back = unit(length(direction) > 0 ? direction : Point(1, -1.3, 0.8)), eye = (low + high) / 2 + back * size * 2
        let right = unit(length(cross(Point(0, 0, 1), back)) > 1e-6 ? cross(Point(0, 0, 1), back) : Point(1, 0, 0)), up = cross(back, right)
        // where a point is seen: across, up, and how near, 1 / its distance, which is straight across a flat face
        func seen(_ p: Point) -> Point {
            let q = p - eye, near = 1 / -dot(q, back)
            return Point(dot(q, right) * near, dot(q, up) * near, near)
        }
        var least = Point(repeating: .infinity), most = -least
        for solid in solids { for corner in solid.corners { let s = seen(Point(corner)); least = pointwiseMin(least, s); most = pointwiseMax(most, s) } }

        let w = width * Self.fine, h = height * Self.fine, margin = Double(8 * Self.fine)
        let scale = min((Double(w) - 2 * margin) / max(most.x - least.x, 1e-9), (Double(h) - 2 * margin) / max(most.y - least.y, 1e-9))
        let middle = (least + most) / 2
        func place(_ p: Point) -> Point {
            let s = seen(p)
            return Point(Double(w) / 2 + (s.x - middle.x) * scale, Double(h) / 2 - (s.y - middle.y) * scale, s.z)
        }

        var depth = [Double](repeating: 0, count: w * h)  // how near what is drawn there is, 0 for nothing
        var colors = [SIMD3<Float>](repeating: .zero, count: w * h)
        let lamp = unit(right * 60 + up * 80 + back * (100 + size * 2))
        for solid in solids {
            let tint = linear(solid.color)
            for t in stride(from: 0, to: solid.corners.count - 2, by: 3) {
                let p = (Point(solid.corners[t]), Point(solid.corners[t + 1]), Point(solid.corners[t + 2]))
                var normal = cross(p.1 - p.0, p.2 - p.0)
                guard length(normal) > 0 else { continue }
                normal = unit(normal)
                if dot(normal, eye - p.0) < 0 { normal = -normal }
                let sky = normal.y / 2 + 0.5, lit = max(dot(normal, lamp), 0) * 2.2 / .pi
                let light = (Point(0.246, 0.279, 0.352) * (1 - sky) + Point(repeating: sky)) * 2 / .pi + Point(repeating: lit)
                let color = SIMD3<Float>(tint * light)

                let a = place(p.0), b = place(p.1), c = place(p.2)
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(area) > 1e-12 else { continue }
                let fromX = max(Int(min(a.x, b.x, c.x) - 0.5), 0), toX = min(Int(max(a.x, b.x, c.x) + 0.5), w - 1)
                let fromY = max(Int(min(a.y, b.y, c.y) - 0.5), 0), toY = min(Int(max(a.y, b.y, c.y) + 0.5), h - 1)
                guard fromX <= toX, fromY <= toY else { continue }
                for y in fromY...toY {
                    for x in fromX...toX {
                        let px = Double(x) + 0.5, py = Double(y) + 0.5
                        let v = ((px - a.x) * (c.y - a.y) - (py - a.y) * (c.x - a.x)) / area
                        let u = ((b.x - a.x) * (py - a.y) - (b.y - a.y) * (px - a.x)) / area
                        guard v >= 0, u >= 0, v + u <= 1 else { continue }
                        let near = a.z + (b.z - a.z) * v + (c.z - a.z) * u, at = y * w + x
                        if near > depth[at] { depth[at] = near; colors[at] = color }
                    }
                }
            }
        }

        // the lines over the faces, those of the edges that nothing is in front of
        for solid in solids {
            let tint = linear(solid.color), dim = dot(tint, Point(0.2126, 0.7152, 0.0722)) < 0.02
            for (lines, strength, radius) in [(solid.smooth, 0.3, 0.5), (solid.sharp, 0.75, 1.0)] {
                let ink = SIMD3<Float>(dim ? tint + (Point(repeating: 0.9) - tint) * strength * 0.3 : tint + (Point(0.005, 0.007, 0.012) - tint) * strength)
                for line in lines {
                    let points = stride(from: 0, to: line.count - 2, by: 3).map { place(Point(line[$0], line[$0 + 1], line[$0 + 2])) }
                    for (from, to) in zip(points, points.dropFirst()) {
                        let steps = max(Int(max(abs(to.x - from.x), abs(to.y - from.y)).rounded(.up)), 1)
                        for step in 0...steps {
                            let p = from + (to - from) * (Double(step) / Double(steps))
                            for y in Int(max(p.y - radius, 0))...Int(max(p.y + radius, 0)) where y < h {
                                for x in Int(max(p.x - radius, 0))...Int(max(p.x + radius, 0)) where x < w {
                                    // a little nearer than it is, so its own faces don't cover it
                                    if p.z * 1.006 > depth[y * w + x] { colors[y * w + x] = ink; depth[y * w + x] = max(depth[y * w + x], p.z) }
                                }
                            }
                        }
                    }
                }
            }
        }

        pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                var sum = SIMD3<Float>.zero, covered = 0
                for j in 0..<Self.fine {
                    for i in 0..<Self.fine {
                        let at = (y * Self.fine + j) * w + x * Self.fine + i
                        if depth[at] > 0 { sum += colors[at]; covered += 1 }
                    }
                }
                guard covered > 0 else { continue }
                let at = (y * width + x) * 4, color = sum / Float(covered)
                for k in 0..<3 { pixels[at + k] = encoded(color[k]) }
                pixels[at + 3] = UInt8(covered * 255 / (Self.fine * Self.fine))
            }
        }
    }

    // of a binary STL file, as the builds write them
    static func corners(stl: Data) -> [SIMD3<Float>]? {
        guard stl.count >= 84 else { return nil }
        return stl.withUnsafeBytes { bytes in
            let count = Int(bytes.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian)
            guard bytes.count == 84 + count * 50 else { return nil }
            func number(_ at: Int) -> Float { Float(bitPattern: bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian) }
            return (0..<count * 3).map { i in
                let at = 96 + i / 3 * 50 + i % 3 * 12
                return SIMD3(number(at), number(at + 4), number(at + 8))
            }
        }
    }
}

private func dot(_ a: Point, _ b: Point) -> Double { (a * b).sum() }
private func cross(_ a: Point, _ b: Point) -> Point { Point(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
private func length(_ a: Point) -> Double { dot(a, a).squareRoot() }
private func unit(_ a: Point) -> Point { a / length(a) }

// light is added up in linear colours, files have them in sRGB
private func linear(_ rgb: Int) -> Point {
    func one(_ v: Int) -> Double { let c = Double(v & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return Point(one(rgb >> 16), one(rgb >> 8), one(rgb))
}
private func encoded(_ v: Float) -> UInt8 {
    let c = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    return UInt8(min(max(c, 0), 1) * 255 + 0.5)
}
