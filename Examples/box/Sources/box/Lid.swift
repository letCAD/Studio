import OCCTSwift

struct Lid {

    let color = "#e8994a"

    var height = 3.0  // 1...20
    var gap = 0.2     // 0...1 Gap around the lid
    var label = 1.0   // toggle: Recess for a label
    var plug = 3.0    // 1...10 Plug depth

    // its underside is z = 0, the plug below it slides into the box
    func shape(for b: Box) throws -> Shape {
        let (w, d) = (b.outerWidth / 2, b.outerDepth / 2)
        let top = try box(Point(-w, -d, 0), Point(w, d, height))
        let inner = try box(Point(-b.width / 2 + gap, -b.depth / 2 + gap, -plug), Point(b.width / 2 - gap, b.depth / 2 - gap, 0))
        let lid = try join(top, inner, "lid")
        guard label > 0.5 else { return lid }
        let recess = try box(Point(-b.width / 3, -b.depth / 4, height - 0.6), Point(b.width / 3, b.depth / 4, height + 1))
        return try cut(lid, [recess], "label recess")
    }
}
