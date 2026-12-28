import LetCAD
import Parts

// A storage bin for Gridfinity baseplates, which other bins stack on.
struct Bin: Solid {

    let color = "#5b8ec4"
    let cell = 42
    let unit = 7      // of height
    let gap = 0.5     // between two bins
    let corner = 3.75
    let wall = 1.2
    let lip = 3.8     // 4.4 would end in a sharp edge
    let rim = 2.6     // how far the lip reaches in

    var columns: Int = 2       // 1...5
    var rows: Int = 1          // 1...5
    var units: Int = 3         // 2...12
    var compartments: Int = 2  // 1...8
    var magnets = true

    var width: Double { columns * cell - gap }
    var depth: Double { rows * cell - gap }
    var height: Double { units * unit }

    var body: some Solid {
        let base = 4.75

        Box(width, depth, height + lip - base)
            .fillet(corner, edges: .vertical)
            .offset(z: base)
            .adding {
                foot
                    .at(Pattern.row(columns, spacing: cell))
                    .at(Pattern.row(rows, spacing: cell, along: .y))
            }
            .subtracting {
                room.offset(z: unit)
                profile(width, depth, toe: 0.7, slope: 1.9).offset(z: height)  // the bin on top stands in it
            }
    }

    var foot: some Solid {
        profile(cell - gap, cell - gap, toe: 0.8, slope: 2.15)
            .subtracting {
                if magnets { Cylinder(d: 6.5, h: 2.4).at(Pattern.corners(26, 26)) }
            }
    }

    // Gridfinity's outline from the side: out at 45°, straight up, and out again.
    func profile(_ width: Double, _ depth: Double, toe: Double, slope: Double) -> some Solid {
        let step = toe + 1.8

        return Box(width - 2 * slope, depth - 2 * slope, step + 1)
            .fillet(corner - slope, edges: .vertical)
            .chamfer(toe, edges: .bottom)
            .adding {
                Box(width, depth, slope + 2)
                    .fillet(corner, edges: .vertical)
                    .chamfer(slope, edges: .bottom)
                    .offset(z: step)
            }
    }

    // Closes in at 45° under the lip, so it prints without supports.
    var room: some Solid {
        let inside = width - 2 * wall
        let neck = 1.2
        let top = height - unit - neck

        return Box(inside, depth - 2 * wall, top)
            .fillet(corner - wall, edges: .vertical)
            .chamfer(rim - wall, edges: .top)
            .subtracting {
                Box(wall, depth, top)
                    .at(Pattern.row(compartments - 1, spacing: (inside + wall) / compartments))
            }
            .adding {
                Box(width - 2 * rim, depth - 2 * rim, neck + 1)
                    .fillet(corner - rim, edges: .vertical)
                    .offset(z: top)
            }
    }
}
