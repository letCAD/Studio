import OCCTSwift

// What goes in the box. Shown, never made.
struct Contents {

    func shape(for b: Box) throws -> Shape {
        try box(Point(-b.width / 2 + 2, -b.depth / 2 + 2, 0), Point(b.width / 2 - 2, b.depth / 2 - 2, b.height * 0.6))
    }
}
