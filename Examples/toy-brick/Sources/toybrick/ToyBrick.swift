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

    var studs: Int = 4  // 2...12
    var rows: Int = 2   // 2...8
    var height = 9.6    // 3.2, 9.6, 19.2
    var play = 0.0      // 0...0.2

    var body: some Solid {
        let tube = pitch * 2.0.squareRoot() - stud  // fills the space between four studs

        Box(studs * pitch - 2 * gap, rows * pitch - 2 * gap, height)
            .hollow(wall: wall - play, open: .bottom)
            .adding {
                Cylinder(d: stud, h: studHeight)
                    .at(Pattern.grid(studs, rows, spacing: pitch))
                    .offset(z: height)
                Cylinder(d: tube - 2 * play, h: height - wall / 2)
                    .subtracting { Cylinder(d: stud, h: height - wall) }
                    .at(Pattern.grid(studs - 1, rows - 1, spacing: pitch))
            }
    }
}
