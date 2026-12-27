import Parts

// Holds the servo from below, and the arms on posts. The top of the wrist is at z = 0, and so is the bottom of this.
struct Base: Solid {

    static let armsAt = 9  // the arms' bottom, above the servo's body

    let color = "#3d4650"
    let thickness = 5
    let back = 52.5  // where it meets the wrist

    let links: Linkage
    let servo: Servo

    var armsAt: Double { Self.armsAt }
    var wristScrews: [SIMD2<Double>] { [[-14, 35], [14, 35], [-14, 46], [14, 46]] }

    var outline: some Profile {
        let r = 8
        return Outline([[-links.side.x, links.side.y], [-links.gear.x - 4, -6], [links.gear.x + 4, -6], [links.side.x, links.side.y],
                        [15, back - r - 14], [15, back - r], [-15, back - r], [-15, back - r - 14]])
            .offset(by: r)
    }

    var body: some Solid {
        outline.extruded(h: thickness)
            .chamfer(0.8, edges: .top)
            .adding {
                Cylinder(d: 11, h: armsAt - links.gap).at(links.fixedPivots)
                Cylinder(d: 5, h: armsAt + links.shoulder).at(links.fixedPivots)  // up to the bearings' inner rings
                Cylinder(d: 8, h: armsAt + links.thickness + links.gap).at(links.columns)
            }
            .subtracting {
                servo.opening(depth: thickness).offset(x: -links.gear.x)
                Hole.tap(.m2, depth: thickness + 1).at(servo.screws).offset(x: -links.gear.x, z: thickness)
                Hole.tap(.m3, depth: 40).at(links.fixedPivots + links.columns).offset(z: 30)
                Hole.clearance(.m4, depth: thickness + 1).at(wristScrews).offset(z: thickness)
            }
    }
}

// Carries the other end of the pivots, so the arms can't tilt. The window shows the teeth.
struct Cover: Solid {

    let color = "#3d4650"
    let thickness = 4

    let links: Linkage

    var body: some Solid {
        let r = 7, post = links.gap + links.bearingTop

        Outline([[-links.side.x, links.side.y], [-links.gear.x, -2], [links.gear.x, -2], [links.side.x, links.side.y],
                 links.columns[1], links.columns[0]])
            .offset(by: r)
            .subtracting {
                Rectangle(13, 22).fillet(4).at(y: 6)
                Circle(d: 6).at(x: -links.gear.x)  // to reach the horn's screw
            }
            .extruded(h: thickness)
            .chamfer(0.8, edges: .top)
            .adding { Cylinder(d: 5, h: post).at(links.fixedPivots).offset(z: -post) }
            .subtracting { Hole.clearance(.m3, depth: thickness + post + 1).at(links.fixedPivots + links.columns).offset(z: thickness) }
    }
}

// Bolts to the end of a robot arm with four M6 screws on a 50 mm circle, as ISO 9409-1-50-4-M6 has them on many small ones.
// Screw it on first, then the gripper on its shelf. It stands behind y = 0, facing the fingers.
struct Wrist: Solid {

    let color = "#8d99a6"
    let thickness = 10
    let shelf = 10  // thick enough for the inserts
    let sticksOut = 24

    let plate: Base

    var body: some Solid {
        let width = 46, rib = 8

        Cylinder(d: 63, h: thickness)
            .fillet(1)
            .subtracting { Hole.counterbore(.m6, depth: thickness + 1).at(Pattern.circle(4, d: 50, startingAt: 45)).offset(z: thickness) }
            .placed(on: Plane(at: [0, thickness + 0.2, 0], facing: .front))
            .adding {
                Box(width, sticksOut + 1, shelf)
                    .fillet(4, edges: .vertical.and(.front))
                    .offset(y: 0.7 - sticksOut / 2, z: -shelf)
                // a rib below, between the screws
                Outline([[-1, -shelf + 1], [sticksOut - 4, -shelf + 1], [sticksOut - 4, -shelf - 1], [0, -27], [-1, -27]])
                    .extruded(h: rib, both: true)
                    .rotated(90, around: .x).rotated(-90)
            }
            .subtracting { Hole.insert(.m4).at(plate.wristScrews).offset(y: -plate.back) }
    }
}
