import LetCAD
import Parts

// Clicks onto the common toy bricks: the studs of the one below hold between its walls and its tubes.
struct ToyBrick: Solid {

    let color = "#d9382c"
    let pitch = 8       // from stud to stud
    let stud = 4.8
    let studHeight = 1.8
    let wall = 1.5
    let gap = 0.1       // to the brick next to it

    var studs = 4       // 2...12
    var rows = 2        // 2...8
    var height = 9.6    // 3.2, 9.6, 19.2
    var play = 0.0      // 0...0.2

    var body: some Solid {
        let tube = pitch * 2.0.squareRoot() - stud  // fills the space between four studs

        Box(studs * pitch - 2 * gap, rows * pitch - 2 * gap, height)
            .hollow(wall: wall - play, open: .bottom)
            .adding {
                grid(studs, rows) { Cylinder(d: stud, h: studHeight).offset(z: height) }
                grid(studs - 1, rows - 1) {
                    Cylinder(d: tube - 2 * play, h: height - wall / 2)
                        .subtracting { Cylinder(d: stud, h: height - wall) }
                }
            }
    }

    func grid(_ columns: Double, _ rows: Double, _ solid: () -> some Solid) -> some Solid {
        solid()
            .at(Pattern.row(columns, spacing: pitch))
            .at(Pattern.row(rows, spacing: pitch, along: .y))
    }
}
