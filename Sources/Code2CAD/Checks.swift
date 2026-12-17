import Foundation
import OCCTSwift

struct BuildError: Error, CustomStringConvertible {
    let description: String
    init(_ step: String) { description = "Stopped at: \(step)" }
}

func mm(_ v: Double) -> String { String(format: "%.2f", v) }

// nil when the check itself failed
func overlap(_ a: Shape, _ b: Shape) -> Double? {
    guard let common = a & b else { return nil }
    return common.solidCount == 0 ? 0 : common.volume
}

// every triangle edge must be shared by exactly two triangles
func openEdges(_ shape: Shape) -> Int? {
    guard let mesh = shape.mesh(linearDeflection: 0.02) else { return nil }
    var ids: [SIMD3<Int>: Int] = [:]
    let points = mesh.vertices.map { v -> Int in
        let key = SIMD3(Int((v.x * 1000).rounded()), Int((v.y * 1000).rounded()), Int((v.z * 1000).rounded()))
        if let id = ids[key] { return id }
        ids[key] = ids.count
        return ids.count - 1
    }
    var uses: [SIMD2<Int>: Int] = [:]
    let indices = mesh.indices.map { points[Int($0)] }
    for i in stride(from: 0, to: indices.count, by: 3) {
        let t = (indices[i], indices[i + 1], indices[i + 2])
        if t.0 == t.1 || t.1 == t.2 || t.0 == t.2 { continue }
        for (a, b) in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] { uses[SIMD2(min(a, b), max(a, b)), default: 0] += 1 }
    }
    return uses.values.count { $0 != 2 }
}
