import LetCAD

struct PipeClip: Solid {

    let color = "#e8994a"
    let wall = 3
    let rounding = 4
    let foot = 4
    let screw = 4.5

    var pipe = 22   // 18...40 Pipe diameter
    var ears = 16   // 14...24 Room for a screw
    var width = 14  // 10...30

    // the right half, from the wall back to the axis. The rules place the bend and the hoop between their neighbours
    var outline: Outline {
        Outline(mirroredAcross: .y) {
            let base = Line("base"), end = Line("end"), ear = Line("ear")
            let bend = Arc("bend", r: rounding, turning: .right), side = Line("side"), hoop = Arc("hoop")

            base.start == .origin
            base.heading == 0
            base.length == pipe / 2 + wall + ears
            end.heading == 90
            end.length == foot
            ear.heading == 180

            bend.tangent(to: ear)
            side.tangent(to: bend)
            side.vertical
            hoop.tangent(to: side)
            hoop.center == [0, pipe / 2]
            hoop.radius == pipe / 2 + wall
            hoop.end.x == 0
        }
    }

    var body: some Solid {
        let hole = Cylinder(d: screw, h: foot + 2).rotated(90, around: .x)
            .offset(x: pipe / 2 + wall + ears - 6, y: foot + 1, z: width / 2)

        outline
            .subtracting {
                Circle(d: pipe).at(y: pipe / 2)
                Rectangle(pipe, pipe)  // the pipe goes in from the wall's side
            }
            .extruded(h: width)
            .subtracting { hole; hole.mirrored(.x) }
    }
}
