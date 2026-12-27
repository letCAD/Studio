import Foundation

// Triangles in a third of the room an STL file takes, to a thousandth of a millimetre: each corner once, in columns, which
// also compress better, then three corners a triangle. Only between programs of the same Studio, so without a version
public enum PackedMesh {
    static let steps: Float = 1000  // in a millimetre

    public static func write(_ positions: [Float]) -> Data {
        struct Corner: Hashable { let x, y, z: Int32 }
        var numbers: [Corner: UInt32] = [:], corners: [Corner] = [], order: [UInt32] = []
        let step = { (v: Float) in Int32((v * steps).rounded()) }
        for i in stride(from: 0, to: positions.count - 2, by: 3) {
            let corner = Corner(x: step(positions[i]), y: step(positions[i + 1]), z: step(positions[i + 2]))
            let number = numbers[corner] ?? UInt32(corners.count)
            if number == corners.count { numbers[corner] = number; corners.append(corner) }
            order.append(number)
        }
        var data = Data()
        func put(_ v: some FixedWidthInteger) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        put(UInt32(corners.count))
        for axis in [\Corner.x, \.y, \.z] { for corner in corners { put(corner[keyPath: axis]) } }
        for number in order { if corners.count > 1 << 16 { put(number) } else { put(UInt16(number)) } }
        return data
    }

    // nil when it isn't one
    public static func read(_ data: Data) -> [Float]? {
        data.withUnsafeBytes { bytes in
            func number<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> T { T(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: T.self)) }
            guard bytes.count >= 4 else { return nil }
            let count = Int(number(0, UInt32.self)), start = 4 + count * 12, size = count > 1 << 16 ? 4 : 2
            guard bytes.count >= start, (bytes.count - start) % (3 * size) == 0 else { return nil }
            var out: [Float] = []
            out.reserveCapacity((bytes.count - start) / size * 3)
            for at in stride(from: start, to: bytes.count, by: size) {
                let corner = size == 4 ? Int(number(at, UInt32.self)) : Int(number(at, UInt16.self))
                guard corner < count else { return nil }
                for axis in 0..<3 { out.append(Float(number(4 + (axis * count + corner) * 4, Int32.self)) / steps) }
            }
            return out
        }
    }
}
