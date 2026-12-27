import Parts

// A block sawn through the middle of its holes, to show their shapes.
struct Holes: Solid {

    let size: Metric
    let spacing: Double

    var body: some Solid {
        let depth = spacing
        let holes = [
            Hole.clearance(size, depth: depth),
            Hole.tap(size, depth: depth),
            Hole.drilled(d: size.diameter, depth: depth / 2, tip: 118),
            Hole.counterbore(size, depth: depth),
            Hole.counterbore(size, depth: depth, head: .button),
            Hole.countersink(size, depth: depth),
            Hole.nutTrap(size, depth: depth),
            Hole.insert(size),
        ]
        let width = Double(holes.count) * spacing

        Box(width, spacing, depth)
            .offset(x: (width - spacing) / 2, y: spacing / 2)
            .subtracting {
                for (i, hole) in holes.enumerated() {
                    hole.offset(x: Double(i) * spacing, z: depth)
                }
            }
    }
}
