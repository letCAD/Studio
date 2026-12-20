import OCCTSwift

// A box with a lid that sits in a recess. All sizes in mm
struct Model {
    var size = Size()
    var lid = Lid()
}

struct Assembly {
    var parts: [(name: String, shape: Shape)] = []
    var references: [(name: String, shape: Shape)] = []
    var clashes: [(name: String, a: Shape, b: Shape)] = []
    var notes: [String] = []
    var info: [String] = []
}

extension Model {
    func build(draft: Bool) throws -> Assembly {
        var a = Assembly()
        let body = try size.body(&a.notes)
        let cover = try lid.build(size)
        let (w, d, h) = (size.width, size.depth, size.height)
        let contents = try box(Point(-w / 2 + 2, -d / 2 + 2, 0), Point(w / 2 - 2, d / 2 - 2, h * 0.6))
        a.parts = [("box", body), ("lid", cover)]
        a.references = [("contents", contents)]
        a.clashes = [("lid / box", cover, body), ("contents / box", contents, body)]
        a.info = ["Outside \(mm(w + 2 * size.wall)) x \(mm(d + 2 * size.wall)) x \(mm(h + size.wall + lid.height)) mm"]
        return a
    }
}

struct Size {
    // code2cad: 10...200 Box: Inside width
    var width: Double = 60
    // code2cad: 10...200 Box: Inside depth
    var depth: Double = 40
    // code2cad: 5...150 Box: Inside height
    var height: Double = 30
    // code2cad: 0.8...6 Box: Wall
    var wall: Double = 2
    // code2cad: 0...10 Box: Corner rounding
    var corner: Double = 3
    // code2cad: color
    var color = "#5b8ec4"

    // open at the top, the floor at height 0 is the inside
    func body(_ notes: inout [String]) throws -> Shape {
        let (w, d) = (width / 2 + wall, depth / 2 + wall)
        let outside = try box(Point(-w, -d, -wall), Point(w, d, height))
        let rounded = fillet(outside, edges(outside) { abs($0.x) > w - 0.01 && abs($0.y) > d - 0.01 }, corner, "corner", &notes)
        return try cut(rounded, [box(Point(-width / 2, -depth / 2, 0), Point(width / 2, depth / 2, height + 1))], "inside")
    }
}

struct Lid {
    // code2cad: 1...20 Lid: Height
    var height: Double = 3
    // code2cad: 0...1 Lid: Gap around the lid
    var gap: Double = 0.2
    // code2cad: toggle Lid: Recess for a label
    var label: Double = 1
    // code2cad: 1...10 Lid: Plug depth
    var plug: Double = 3
    // code2cad: color lid
    var color = "#e8994a"

    func build(_ s: Size) throws -> Shape {
        let (w, d) = (s.width / 2 + s.wall, s.depth / 2 + s.wall)
        let top = try box(Point(-w, -d, s.height), Point(w, d, s.height + height))
        let inner = try box(Point(-s.width / 2 + gap, -s.depth / 2 + gap, s.height - plug), Point(s.width / 2 - gap, s.depth / 2 - gap, s.height))
        let lid = try join(top, inner, "lid")
        guard label > 0.5 else { return lid }
        let recess = try box(Point(-s.width / 3, -s.depth / 4, s.height + height - 0.6), Point(s.width / 3, s.depth / 4, s.height + height + 1))
        return try cut(lid, [recess], "label recess")
    }
}
