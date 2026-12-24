import LetCAD

struct Cube2: Solid {

    var side = 37.5  // 10...80

    var body: some Solid {
        Box(side)
            .color("#5b8ec4")
    }
}
