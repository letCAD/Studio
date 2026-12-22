import LetCAD

struct Cube: Solid {

    let color = "#f2b500"
    let side = 60

    // 2...20
    var edgeRounding = 8.0

    var body: some Solid {
        Box(side)
            .rounded(edgeRounding)
    }
}
