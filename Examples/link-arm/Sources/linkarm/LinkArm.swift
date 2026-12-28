import LetCAD

struct LinkArm: Solid {

    let color = "#5b8ec4"
    let thickness = 6

    var distance = 60  // 40...100 Between the holes
    var big = 16       // 12...20 Big end radius
    var small = 9      // 6...12 Small end radius
    var bore = 8       // 4...10 Hole diameter

    // two round ends and the lines that touch both: nobody works out where they meet
    var outline: Outline {
        Outline {
            let bottom = Line("bottom"), right = Arc("small end", r: small)
            let top = Line("top"), left = Arc("big end", r: big)

            left.center == .origin
            right.center == [distance, 0]

            right.tangent(to: bottom)
            top.tangent(to: right)
            left.tangent(to: top)
            bottom.tangent(to: left)
        }
    }

    var body: some Solid {
        outline
            .subtracting {
                Circle(d: bore)
                Circle(d: bore).at(x: distance)
            }
            .extruded(h: thickness)
    }
}
