import Parts

// Turns with the other gear arm. The left one sits on the servo's horn, the right one on a bearing.
// Its pivot on the base is at the origin and it points to the front.
struct GearArm: Solid {

    let color = "#e0a030"

    let links: Linkage
    let play: Double
    let horn: Servo.Horn?

    // On one arm a tooth points straight at the other arm, and on the other a gap does. Teeth only where they ever meet
    var outline: some Profile {
        let step = 360.0 / links.teeth

        return Gear(teeth: links.teeth, module: links.module, play: play, only: -6...2)
            .rotated(180 + (horn == nil ? step / 2 : 0))
            .adding { Slot(links.reach + links.eye, links.eye).rotated(90).at(y: -links.reach / 2) }
    }

    var body: some Solid {
        outline.extruded(h: links.thickness)
            .subtracting {
                links.seat.offset(y: -links.reach)
                if let horn {
                    horn.outline.offset(by: 0.15).extruded(h: horn.height).offset(z: Servo().hornAt - Base.armsAt)
                    Cylinder(d: 7.5, h: 2).offset(z: -1)
                    Cylinder(d: 5, h: links.thickness + 2).offset(z: -1)  // for the screw that holds the horn
                } else {
                    links.seat
                }
            }
    }
}

// Keeps the finger parallel.
struct SideArm: Solid {

    let color = "#5b8ec4"

    let links: Linkage

    var body: some Solid {
        Slot(links.reach + links.eye, links.eye).rotated(90).at(y: -links.reach / 2)
            .extruded(h: links.thickness)
            .subtracting {
                links.seat
                links.seat.offset(y: -links.reach)
            }
    }
}
