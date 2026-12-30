import Parts

// The cells, and in front of them the coin and button ones, which are low.
struct Batteries: Assembly {

    let spacing = 40
    let columns: Int = 5

    var body: some Assembly {
        for (i, size) in Battery.Size.allCases.enumerated() {
            Battery(size)
                .offset(x: i % columns * spacing, y: -(i / columns) * spacing)
                .part("battery \(size.rawValue)")
        }
        // a block with the pocket for a CR2032, which sticks out a little to be taken
        Box(30, 30, 8)
            .subtracting { Battery(.cr2032).seat(depth: 2.5).offset(z: 8) }
            .offset(x: columns * spacing, y: -spacing)
            .part("battery seat")
    }
}
