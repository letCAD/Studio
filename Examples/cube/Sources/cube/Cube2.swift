import LetCAD

struct Cube2: Solid {

    var side = 37.5  // 10...80
    var rounding = 2.3  // 0...10
    var rounding2 = 2  // 0...10

    var body: some Solid {
        Box(side)
            .fillet(rounding2, edges: .top)
            .color("#5b8ec4")
    }
}
