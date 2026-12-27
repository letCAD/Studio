#if !canImport(CryptoKit)
import Foundation

// CryptoKit's, for Linux: FIPS 180-4
enum SHA256 {
    private static let primes: [Int] = {
        var found: [Int] = []
        for n in 2... where found.count < 64 && !found.contains(where: { n % $0 == 0 }) { found.append(n); if found.count == 64 { break } }
        return found
    }()
    // the first 32 bits after the point of the primes' square and cube roots
    private static let start: [UInt32] = primes.prefix(8).map { fraction(Double($0).squareRoot()) }
    private static let keys: [UInt32] = primes.map { fraction(cbrt(Double($0))) }
    private static func fraction(_ root: Double) -> UInt32 { UInt32((root - root.rounded(.down)) * 4_294_967_296) }

    static func hash(data: Data) -> [UInt8] {
        var bytes = [UInt8](data)
        bytes.append(0x80)
        bytes += [UInt8](repeating: 0, count: (120 - bytes.count % 64) % 64)
        withUnsafeBytes(of: UInt64(data.count * 8).bigEndian) { bytes += $0 }

        func turn(_ x: UInt32, _ n: UInt32) -> UInt32 { x >> n | x << (32 - n) }
        var state = start, w = [UInt32](repeating: 0, count: 64)
        for block in stride(from: 0, to: bytes.count, by: 64) {
            for i in 0..<16 { w[i] = (0..<4).reduce(0) { $0 << 8 | UInt32(bytes[block + 4 * i + $1]) } }
            for i in 16..<64 {
                let a = w[i - 15], b = w[i - 2]
                let x = turn(a, 7) ^ turn(a, 18) ^ a >> 3, y = turn(b, 17) ^ turn(b, 19) ^ b >> 10
                w[i] = w[i - 16] &+ x &+ w[i - 7] &+ y
            }
            var s = state
            for i in 0..<64 {
                let x = turn(s[4], 6) ^ turn(s[4], 11) ^ turn(s[4], 25), choice = s[4] & s[5] ^ ~s[4] & s[6]
                let one = s[7] &+ x &+ choice &+ keys[i] &+ w[i]
                let y = turn(s[0], 2) ^ turn(s[0], 13) ^ turn(s[0], 22), most = s[0] & s[1] ^ s[0] & s[2] ^ s[1] & s[2]
                s = [one &+ y &+ most, s[0], s[1], s[2], s[3] &+ one, s[4], s[5], s[6]]
            }
            for i in 0..<8 { state[i] &+= s[i] }
        }
        return state.flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> (24 - 8 * UInt32($0))) } }
    }
}
#endif
