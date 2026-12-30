import Parts

// Standing on their undersides, and next to them a plate with the opening and the screw holes for the last one.
struct Servos: Assembly {

    let spacing = 40

    var body: some Assembly {
        for (i, size) in Servo.Size.allCases.enumerated() {
            Servo(size)
                .offset(x: i * spacing, z: size.dimensions.toTabs)
                .part("servo \(size.rawValue)")
        }

        let servo = Servo(.hs422)
        Box(35, 90, 4)
            .cut(on: .top) { servo.cutout() }
            .hole(servo.screw.tapDrill, on: .top, at: servo.screws)
            .offset(x: 4 * spacing)
            .part("servo plate")
    }
}
