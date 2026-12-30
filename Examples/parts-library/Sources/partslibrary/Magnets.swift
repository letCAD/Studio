import Parts

// The usual sizes, and next to them a block with the pocket for the last one.
struct Magnets: Assembly {

    let spacing = 15

    var body: some Assembly {
        let magnets = [Magnet(d: 6, h: 2), Magnet(d: 6, h: 3), Magnet(d: 8, h: 3), Magnet(d: 10, h: 2), Magnet(d: 10, h: 3)]

        for (i, magnet) in magnets.enumerated() {
            magnet
                .offset(x: i * spacing)
                .part("magnet \(Int(magnet.diameter)) x \(Int(magnet.height))")
        }
        Box(20, 20, 6)
            .cut(on: .top) { Hole.magnet(d: 10, h: 3) }
            .offset(x: 6 * spacing)
            .part("magnet seat")
    }
}
