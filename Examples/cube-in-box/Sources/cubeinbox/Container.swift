import LetCAD

// Fits whatever is in it.
struct Container: Solid {

    let color = "#5b8ec4"
    let gap = 1
    var wall = 8  // 2...10

    @PartsBuilder var content: Parts

    var body: some Solid {
        Box(content.size + 2 * (gap + wall))
            .hollow(wall: wall, open: .top)
        content.offset(z: wall)
    }
}
