import OCCTSwift

struct Box {

    let color = "#5b8ec4"

    var width = 60.0   // 10...200 Inside width
    var depth = 40.0   // 10...200 Inside depth
    var height = 30.0  // 5...150 Inside height
    var wall = 2.0     // 0.8...6
    var corner = 3.0   // 0...10 Corner rounding

    var outerWidth: Double { width + 2 * wall }
    var outerDepth: Double { depth + 2 * wall }
    var top: Double { height + wall }

    // open at the top, standing on z = 0
    func shape(_ notes: inout [String]) throws -> Shape {
        let (w, d) = (outerWidth / 2, outerDepth / 2)
        let outside = try box(Point(-w, -d, 0), Point(w, d, top))
        let rounded = fillet(outside, edges(outside) { abs($0.x) > w - 0.01 && abs($0.y) > d - 0.01 }, corner, "corner", &notes)
        return try cut(rounded, [box(Point(-width / 2, -depth / 2, wall), Point(width / 2, depth / 2, top + 1))], "inside")
    }
}
