import Code2CADCore
import Foundation

// A PNG file of red, green, blue and alpha bytes
enum PNG {
    static func data(_ pixels: [UInt8], width: Int, height: Int) -> Data {
        var rows: [UInt8] = []
        rows.reserveCapacity(height * (width * 4 + 1))
        for y in 0..<height {
            rows.append(2)  // each row as what differs from the one above it, which packs better
            for i in y * width * 4..<(y + 1) * width * 4 { rows.append(pixels[i] &- (y > 0 ? pixels[i - width * 4] : 0)) }
        }
        var packed: [UInt8] = [0x78, 0x01]  // zlib's format
        if let small = ThreeMF.deflated(Data(rows)) {
            packed += small
        } else {  // in stored blocks of up to 65535 bytes
            for start in stride(from: 0, to: rows.count, by: 65535) {
                let end = min(start + 65535, rows.count), count = UInt16(end - start)
                packed += [end == rows.count ? 1 : 0, UInt8(count & 255), UInt8(count >> 8), UInt8(~count & 255), UInt8(~count >> 8)]
                packed += rows[start..<end]
            }
        }
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in rows { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        packed += bytes(b << 16 | a)

        var file: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        func add(_ name: String, _ content: [UInt8]) {
            let named = Array(name.utf8) + content
            file += bytes(UInt32(content.count)) + named + bytes(checksum(named))
        }
        add("IHDR", bytes(UInt32(width)) + bytes(UInt32(height)) + [8, 6, 0, 0, 0])
        add("IDAT", packed)
        add("IEND", [])
        return Data(file)
    }

    private static func bytes(_ v: UInt32) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 255) } }

    // CRC-32
    private static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var sum: UInt32 = 0xFFFFFFFF
        for byte in bytes {
            sum ^= UInt32(byte)
            for _ in 0..<8 { sum = sum & 1 == 1 ? sum >> 1 ^ 0xEDB88320 : sum >> 1 }
        }
        return ~sum
    }
}
