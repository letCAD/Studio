import Parts

// The base, the ring and the lid have the same outline, with six ears for the screws that hold them together.
struct Case {

    static let screw = Metric.m4

    let gears: GearSet

    var teeth: Double { gears.module * (gears.ring + 2.5) }  // the diameter to the bottom of the ring's teeth
    var screws: [SIMD2<Double>] { Pattern.circle(6, d: teeth + 10, startingAt: 30) }

    var outline: some Profile {
        Circle(d: teeth + 7)
            .adding { for p in screws { Circle(d: 12).at(x: p.x, y: p.y) } }
            .fillet(4)
    }
}

struct Base: Solid {

    let color = "#3d4650"
    let thickness = 8
    let bearing = Bearing.Size.b688  // for the input shaft

    let gears: GearSet

    var body: some Solid {
        let shell = Case(gears: gears)

        shell.outline.extruded(h: thickness)
            .chamfer(1, edges: .bottom)
            .subtracting {
                Bearing(bearing).seat(through: thickness).offset(z: thickness)
                Hole.tap(Case.screw, depth: thickness + 1).at(shell.screws).offset(z: thickness)
            }
    }
}

// The teeth go all the way up, so it prints without supports and the carrier goes in from either end.
struct Ring: Solid {

    let color = "#8d99a6"

    let gears: GearSet
    let height: Double

    var body: some Solid {
        let shell = Case(gears: gears)

        shell.outline
            .subtracting {
                Teeth(count: gears.ring, module: gears.module, play: gears.play, inside: true).outline
                for p in shell.screws { Circle(d: Case.screw.clearance()).at(x: p.x, y: p.y) }
            }
            .extruded(h: height)
    }
}

struct Lid: Solid {

    let color = "#3d4650"
    let thickness = 10
    let bearing = Bearing.Size.b6001  // for the output shaft

    let gears: GearSet

    var head: Double { SocketHeadScrew.head(Case.screw).height }

    var body: some Solid {
        let shell = Case(gears: gears)

        shell.outline.extruded(h: thickness)
            .chamfer(1, edges: .top)
            .cut(on: .top, depth: 0.6) { Text("\(gears.ratio) : 1", size: 8).at(y: -24) }
            .subtracting {
                Bearing(bearing).seat(through: thickness).rotated(180, around: .x)
                Hole.counterbore(Case.screw, depth: thickness + 1).at(shell.screws).offset(z: thickness)
            }
    }
}
