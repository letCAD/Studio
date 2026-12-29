import Foundation

struct V3: Equatable, Sendable {
    var x, y, z: Double
    static let zero = V3(0, 0, 0)
    init(_ x: Double, _ y: Double, _ z: Double) { (self.x, self.y, self.z) = (x, y, z) }
    init(_ a: [Double]) { self.init(a[0], a[1], a[2]) }
    var array: [Double] { [x, y, z] }
    var length: Double { dot(self).squareRoot() }
    var unit: V3 { let l = length; return l > 0 ? self * (1 / l) : self }
    func dot(_ b: V3) -> Double { x * b.x + y * b.y + z * b.z }
    func cross(_ b: V3) -> V3 { V3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    static func + (a: V3, b: V3) -> V3 { V3(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: V3, b: V3) -> V3 { V3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (a: V3, k: Double) -> V3 { V3(a.x * k, a.y * k, a.z * k) }
    static prefix func - (a: V3) -> V3 { a * -1 }
    static func += (a: inout V3, b: V3) { a = a + b }
}

struct Box3 {
    var low = V3(.infinity, .infinity, .infinity), high = V3(-.infinity, -.infinity, -.infinity)
    init(_ points: some Sequence<V3>) { for p in points { add(p) } }
    init(_ corners: [[Double]]) { (low, high) = (V3(corners[0]), V3(corners[1])) }
    mutating func add(_ p: V3) {
        low = V3(min(low.x, p.x), min(low.y, p.y), min(low.z, p.z))
        high = V3(max(high.x, p.x), max(high.y, p.y), max(high.z, p.z))
    }
    var size: V3 { high - low }
    // the same place in another box: a third of the way along stays a third of the way along
    func moved(_ p: V3, to other: Box3) -> V3 {
        func along(_ p: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { b - a > 1e-6 ? c + (p - a) / (b - a) * (d - c) : p + c - a }
        return V3(along(p.x, low.x, high.x, other.low.x, other.high.x), along(p.y, low.y, high.y, other.low.y, other.high.y), along(p.z, low.z, high.z, other.low.z, other.high.z))
    }
}

struct Triangle {
    let a, b, c: V3
    var across: V3 { (b - a).cross(c - a) }  // twice the area, along the normal

    // the point of it nearest to p (Ericson, Real-Time Collision Detection, 5.1.5)
    func nearest(_ p: V3) -> V3 {
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = ab.dot(ap), d2 = ac.dot(ap)
        if d1 <= 0, d2 <= 0 { return a }
        let bp = p - b, d3 = ab.dot(bp), d4 = ac.dot(bp)
        if d3 >= 0, d4 <= d3 { return b }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0, d1 >= 0, d3 <= 0 { return a + ab * (d1 / (d1 - d3)) }
        let cp = p - c, d5 = ab.dot(cp), d6 = ac.dot(cp)
        if d6 >= 0, d5 <= d6 { return c }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0, d2 >= 0, d6 <= 0 { return a + ac * (d2 / (d2 - d6)) }
        let va = d3 * d6 - d5 * d4
        if va <= 0, d4 - d3 >= 0, d5 - d6 >= 0 { return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))) }
        let k = 1 / (va + vb + vc)
        return a + ab * (vb * k) + ac * (vc * k)
    }

    // how far along a ray it is met, from either side
    func hit(from p: V3, along d: V3) -> Double? {
        let e1 = b - a, e2 = c - a, h = d.cross(e2), det = e1.dot(h)
        guard abs(det) > 1e-12 else { return nil }
        let s = p - a, u = s.dot(h) / det
        guard u >= 0, u <= 1 else { return nil }
        let q = s.cross(e1), v = d.dot(q) / det
        guard v >= 0, u + v <= 1 else { return nil }
        let t = e2.dot(q) / det
        return t >= 0 ? t : nil
    }
}
