import Foundation

// Triangles in STL files, as the builds write them (binary) or as text, nine numbers a triangle
public enum STL {
    public static func read(_ data: Data) -> [Float] {
        if data.count >= 84 {
            let count = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian) }
            if data.count == 84 + count * 50 {
                var out = [Float]()
                out.reserveCapacity(count * 9)
                data.withUnsafeBytes { bytes in
                    for i in 0..<count {
                        for k in 0..<9 {
                            out.append(Float(bitPattern: bytes.loadUnaligned(fromByteOffset: 84 + i * 50 + 12 + k * 4, as: UInt32.self).littleEndian))
                        }
                    }
                }
                return out
            }
        }
        var out = [Float]()
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard words.count == 4, words[0] == "vertex" else { continue }
            out += words.dropFirst().map { Float($0) ?? 0 }
        }
        return out
    }

    // binary, with each triangle's normal worked out from its corners
    // of the box around all of these files: width, depth and height
    public static func size(_ files: [Data]) -> SIMD3<Double>? {
        var lo = SIMD3<Float>(repeating: .infinity), hi = -lo
        for file in files {
            let p = read(file)
            for i in stride(from: 0, to: p.count - 2, by: 3) {
                let at = SIMD3(p[i], p[i + 1], p[i + 2])
                (lo, hi) = (pointwiseMin(lo, at), pointwiseMax(hi, at))
            }
        }
        return lo.x > hi.x ? nil : SIMD3(Double(hi.x - lo.x), Double(hi.y - lo.y), Double(hi.z - lo.z))
    }

    public static func write(_ positions: [Float]) -> Data {
        let count = positions.count / 9
        var data = Data(count: 80)
        func put(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func put(_ f: Float) { put(f.bitPattern) }
        put(UInt32(count))
        for i in 0..<count {
            let p = (0..<9).map { positions[i * 9 + $0] }
            let u = (p[3] - p[0], p[4] - p[1], p[5] - p[2]), v = (p[6] - p[0], p[7] - p[1], p[8] - p[2])
            var n = (u.1 * v.2 - u.2 * v.1, u.2 * v.0 - u.0 * v.2, u.0 * v.1 - u.1 * v.0)
            let length = (n.0 * n.0 + n.1 * n.1 + n.2 * n.2).squareRoot()
            if length > 0 { n = (n.0 / length, n.1 / length, n.2 / length) }
            [n.0, n.1, n.2].forEach(put)
            p.forEach(put)
            data.append(contentsOf: [0, 0])
        }
        return data
    }
}
