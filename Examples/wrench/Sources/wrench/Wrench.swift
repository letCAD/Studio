import LetCAD

struct Wrench: Solid {

    let color = "#c8553d"
    let play = 0.2
    let fillet = 8

    // 7, 8, 10, 13, 17
    var size = 10
    // 80...180
    var length = 110
    // 5...12
    var thickness = 7
    // 0...30
    var tilt = 15

    var body: some Solid {
        let openEnd = Circle(d: size * 2.3).at(x: -length / 2)
        let ringEnd = Circle(d: size * 1.9).at(x: length / 2)
        let nut = Outline.regular(6, acrossFlats: size).offset(by: play / 2, sharp: true)
        let jaw = nut.adding { Rectangle(size * 2, size + play).at(x: -size) }  // the nut, and the way in to it

        Rectangle(length, size * 1.1)
            .adding { openEnd; ringEnd }
            .rounded(fillet)
            .extruded(h: thickness * 0.6, both: true)
            .adding {
                openEnd.extruded(h: thickness, both: true)
                ringEnd.extruded(h: thickness, both: true)
            }
            .subtracting {
                jaw.extruded(h: thickness + 2, both: true).rotated(tilt).offset(x: -length / 2)
                nut.extruded(h: thickness + 2, both: true).offset(x: length / 2)
            }
            // the lowest face looking up is the handle's
            .cut(onFace: .facing(.top).at(.bottom), depth: 0.6) { Text("\(Int(size))", size: size * 0.7) }
    }
}
