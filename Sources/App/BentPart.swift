import AppKit
import SceneKit
import StudioCore

// A tested part as it bends, coloured by how far each point moves or by its stress, and the parts that hold it up. And what holds and
// presses on a part while its test is set up
enum BentPart {
    // dark for nothing, yellow for the most; even steps to the eye, also without telling red from green
    static let ramp = [0x440154, 0x414487, 0x2a788e, 0x22a884, 0x7ad151, 0xfde725]
    // SceneKit takes a point's colour as light, not as it is written
    private static let light: [SIMD3<Float>] = ramp.map { rgb in
        func one(_ shift: Int) -> Float { let c = Float((rgb >> shift) & 0xff) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return SIMD3(one(16), one(8), one(0))
    }

    private static func color(_ t: Double) -> SIMD3<Float> {
        let x = Float(min(max(t.isFinite ? t : 0, 0), 1)) * Float(light.count - 1), i = min(Int(x), light.count - 2)
        return light[i] + (light[i + 1] - light[i]) * (x - Float(i))
    }

    @MainActor static func nodes(_ bent: TestTool.Bent, size: Float) -> [SCNNode] {
        let r = bent.result, scale = bent.drawing.share * bent.drawing.times, top = bent.top > 0 ? bent.top : 1
        var nodes = [node(r.points, r.triangles, r.moves, r.stress)] + r.supports.map { node($0.points, $0.triangles, $0.moves, $0.stress) }

        func node(_ points: [Double], _ triangles: [Int], _ moves: [Double], _ stress: [Double]) -> SCNNode {
            func vector(_ all: [Double], _ i: Int) -> SIMD3<Double> { SIMD3(all[3 * i], all[3 * i + 1], all[3 * i + 2]) }
            let count = min(points.count, moves.count) / 3
            let at = (0..<count).map { SIMD3<Float>(vector(points, $0) + vector(moves, $0) * scale) }
            let colors = (0..<count).map { color((bent.drawing.by == .moves ? simd_length(vector(moves, $0)) : $0 < stress.count ? stress[$0] : 0) / top) }
            var normals = [SIMD3<Float>](repeating: .zero, count: count)
            for t in stride(from: 0, to: triangles.count - 2, by: 3) {
                let (a, b, c) = (triangles[t], triangles[t + 1], triangles[t + 2]), across = simd_cross(at[b] - at[a], at[c] - at[a])
                normals[a] += across; normals[b] += across; normals[c] += across
            }
            func source(_ vectors: [SIMD3<Float>], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
                SCNGeometrySource(data: vectors.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: semantic, vectorCount: count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
                                  dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
            }
            let geometry = SCNGeometry(sources: [source(at, .vertex), source(normals.map { simd_length($0) > 0 ? simd_normalize($0) : SIMD3(0, 0, 1) }, .normal), source(colors, .color)],
                                       elements: [SCNGeometryElement(indices: triangles.map(Int32.init), primitiveType: .triangles)])
            geometry.materials = [ModelView.Coordinator.material(.white)]
            return SCNNode(geometry: geometry)
        }

        // the mark follows the point it is on
        if let spot = (bent.drawing.by == .moves ? r.most : r.worst)?.point, spot.count == 3, r.points.count == r.moves.count, !r.points.isEmpty {
            func far(_ i: Int) -> Double { (0..<3).reduce(0) { let d = r.points[i + $1] - spot[$1]; return $0 + d * d } }
            let best = stride(from: 0, to: r.points.count - 2, by: 3).min { far($0) < far($1) }!
            for (color, radius, order) in [(0x111111, 0.0085, 111), (0xffffff, 0.006, 112)] {
                let dot = SCNNode(geometry: SCNSphere(radius: CGFloat(size) * radius))
                dot.geometry?.materials = [over(nsColor(color))]
                dot.simdPosition = SIMD3((0..<3).map { Float(r.points[best + $0] + r.moves[best + $0] * scale) })
                dot.renderingOrder = order
                nodes.append(dot)
            }
        }
        return nodes
    }

    // a disc where it is held or pressed, and an arrow the way it is pushed. size: of the model
    @MainActor static func nodes(_ mark: TestTool.Mark, size: Float) -> [SCNNode] {
        let color = nsColor(mark.push == nil ? 0x2563eb : 0xe11d1d), length = CGFloat(size) * 0.12
        func node(_ geometry: SCNGeometry, at: SIMD3<Float>, along way: SIMD3<Float>, _ opacity: CGFloat, _ order: Int) -> SCNNode {
            geometry.materials = [over(color, opacity)]
            let node = SCNNode(geometry: geometry)
            (node.simdPosition, node.simdOrientation, node.renderingOrder) = (at, simd_quatf(from: SIMD3(0, 1, 0), to: way), order)
            return node
        }
        func unit(_ v: SIMD3<Double>) -> SIMD3<Float> {
            let v = simd_length(v) > 0 ? simd_normalize(v) : SIMD3(0, 0, 1)
            return v.y < -0.99999 ? simd_normalize(SIMD3(0.001, -1, 0)) : SIMD3(v)  // no single way to turn right round
        }
        let at = SIMD3<Float>(mark.at)
        var nodes = [node(SCNCylinder(radius: mark.radius.map { CGFloat($0) } ?? length * 0.19, height: 0.001), at: at, along: unit(mark.normal), 0.45, 109)]
        if let push = mark.push {
            let way = unit(push)
            nodes.append(node(SCNCone(topRadius: 0, bottomRadius: length * 0.12, height: length * 0.32), at: at - way * Float(length * 0.16), along: way, 0.9, 110))
            nodes.append(node(SCNCylinder(radius: length * 0.035, height: length * 0.7), at: at - way * Float(length * 0.65), along: way, 0.9, 110))
        }
        return nodes
    }

    // seen through the parts in front
    private static func over(_ color: NSColor, _ opacity: CGFloat = 1) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        material.transparency = opacity
        material.readsFromDepthBuffer = false
        material.writesToDepthBuffer = false
        return material
    }
}
