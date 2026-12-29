import Foundation
import Parts

// The skeleton of a quadcopter in an X. The propellers set how large it is: the arms reach just far enough to keep them apart.
struct DroneFrame: Assembly {

    let steel: Color = "#c9ccd1"

    var propeller = 5     // 4...7 Propeller, in inches
    var armWidth = 16     // 12...20
    var armThickness = 5  // 3...8
    var deck = 28         // 22...40 Room between the plates
    var electronics = true

    var body: some Assembly {
        let layout = Layout(propeller: propeller * 25.4)
        let clamp = Clamp(layout: layout), main = MainPlate(layout: layout), top = TopPlate(layout: layout)
        let arm = Arm(reach: layout.reach, width: armWidth, thickness: armThickness)
        let screw = Layout.screw, nut = HexNut(screw)

        // from the bottom up
        let armsAt = clamp.thickness
        let armsTop = armsAt + armThickness
        let deckAt = armsTop + main.thickness
        let topAt = deckAt + deck

        clamp
        for (name, angle) in [("back left", 135), ("front left", 225), ("front right", 315), ("back right", 45)] {
            arm.rotated(angle).offset(z: armsAt).part("\(name) arm")
        }
        main.offset(z: armsTop)
        for (i, post) in layout.posts.enumerated() {
            Standoff(screw, height: deck)
                .offset(x: post.x, y: post.y, z: deckAt)
                .color("#e8a33d").material(.aluminium6061)
                .part("standoff \(i + 1)")
        }
        top.offset(z: topAt)

        // bought
        ButtonHeadScrew(screw, length: ScrewLength.longest(upTo: deckAt + nut.height + 2))
            .rotated(180, around: .x)
            .at(layout.inner)
            .ghost("arm screws").color(steel)
        ButtonHeadScrew(screw, length: ScrewLength.longest(upTo: deckAt + 18))  // the electronics stand on these
            .rotated(180, around: .x)
            .at(layout.stack)
            .ghost("stack screws").color(steel)
        nut.at(layout.inner + layout.stack).offset(z: deckAt)
            .ghost("nuts").color(steel)
        ButtonHeadScrew(screw, length: 6)
            .rotated(180, around: .x)
            .at(layout.posts)
            .offset(z: armsTop)
            .ghost("lower deck screws").color(steel)
        ButtonHeadScrew(screw, length: 6)
            .at(layout.posts)
            .offset(z: topAt + top.thickness)
            .ghost("upper deck screws").color(steel)

        if electronics {
            FlightStack().offset(z: deckAt + 5).ghost()
            Motor().at(layout.motors).offset(z: armsTop).ghost("motors")
            ButtonHeadScrew(screw, length: ScrewLength.longest(upTo: armThickness + 4))
                .rotated(180, around: .x)
                .at(Motor.screws).rotated(45)  // as the arms are
                .at(layout.motors)
                .offset(z: armsAt)
                .ghost("motor screws").color(steel)
            Propeller(diameter: layout.propeller).at(layout.motors).offset(z: armsTop + Motor.seat).ghost("propellers")
        }
    }

    var info: [String] {
        [String(format: "%.0f mm from motor to motor, across the middle", 2 * Layout(propeller: propeller * 25.4).reach)]
    }
}
