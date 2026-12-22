import LetCAD

struct Contents: Solid {

    let color = "#d9c65a"

    let width: Double
    let depth: Double
    let height: Double

    var body: some Solid {
        Box(width, depth, height)
    }
}
