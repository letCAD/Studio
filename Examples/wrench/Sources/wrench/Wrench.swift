import Shapes

// A wrench with an open end and a ring end. It is drawn flat first, by joining, rounding, growing and cutting sketches, and
// only then made thick.
struct Wrench: Solid {
    // code2cad: 7, 8, 10, 13, 17 Nut: Across flats
    var size: Double = 10
    // code2cad: 0...0.5 Nut: Play
    var play: Double = 0.2
    // code2cad: 80...180 Wrench: Length, between the ends' middles
    var length: Double = 110
    // code2cad: 5...12 Wrench: Thickness
    var thickness: Double = 7
    // code2cad: 0...30 Wrench: Tilt of the open end
    var tilt: Double = 15
    // code2cad: 0...12 Wrench: Rounding where the handle meets the ends
    var fillet: Double = 8
    // code2cad: color
    var color = "#c8553d"

    var body: some Solid {
        let openEnd = Circle(d: size * 2.3).at(x: -length / 2), ringEnd = Circle(d: size * 1.9).at(x: length / 2)
        let handle = Rectangle(length, size * 1.1)
        // grown on every side by half the play, its corners kept sharp
        let nut = Outline.regular(6, acrossFlats: size).offset(by: play / 2, sharp: true)
        // the nut, and the way in to it
        let jaw = nut.adding { Rectangle(size * 2, size + play).at(x: -size) }
        let holes = Group {
            jaw.extruded(h: thickness + 2, both: true).rotated(tilt).offset(x: -length / 2)
            nut.extruded(h: thickness + 2, both: true).offset(x: length / 2)
        }

        // rounded before the nut is cut out, so only the corners between the handle and the ends are filled
        handle.adding { openEnd; ringEnd }.rounded(fillet)
            // half above the ground and half below, so thin and thick share a middle
            .extruded(h: thickness * 0.6, both: true)
            .adding {
                openEnd.extruded(h: thickness, both: true)
                ringEnd.extruded(h: thickness, both: true)
            }
            .subtracting { holes }
            // of the faces looking up, the lowest is the handle's
            .cut(onFace: .facing(.top).at(.bottom), depth: 0.6) { Text("\(Int(size))", size: size * 0.7) }
    }
}
