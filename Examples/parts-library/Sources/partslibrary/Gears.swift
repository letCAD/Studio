import Parts

// Two pairs that run together: helical gears side by side, and a gear in a ring.
struct Gears: Assembly {

    let module = 1.5
    let width = 10

    var body: some Assembly {
        let small = Gear(teeth: 16, module: module), large = Gear(teeth: 32, module: module)
        let ring = Gear(teeth: 48, module: module, inside: true)

        large.extruded(h: width, helix: 20)
            .part("helical gear")
        small.extruded(h: width, helix: -20)
            .rotated(180 / small.teeth)  // a gap where the other has a tooth
            .offset(x: large.distance(to: small))
            .part("helical pinion")

        Circle(d: ring.outer + 8)
            .subtracting { ring }
            .extruded(h: width)
            .offset(x: 110)
            .part("ring gear")
        small.extruded(h: width)
            .offset(x: 110 + ring.distance(to: small))
            .part("ring pinion")
    }
}
