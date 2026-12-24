import LetCAD
import Parts

// Holds a screw level above a surface. The nut and the washer slide in from below.
struct ScrewMount: Solid {
    let color = "#9dcfed"

    let depth = 20
    let housing = 17
    let rounding = 0.8
    let washer = 11

    var width = 50        // 48...90
    var thickness = 4     // 2...8
    var screw = 5.2       // 3...6
    var screwLength = 12  // 11...16
    var nut = 8.2         // 5.5...9
    var nutHeight = 4     // 2...5

    var axis: Double { housing / 2 }  // the screw's height

    var body: some Solid {
        let nutSlot = axis + nut / 2 + 0.4

        plate
            .adding { dome }
            .cut(on: .back, from: .bottom, start: 3, depth: 3) { Arch(washer, h: axis) }
            .cut(on: .back, from: .bottom, start: 6, depth: .mm(nutHeight)) { Rectangle(nut, nutSlot).at(y: nutSlot / 2) }
            .subtracting {
                Hole.drilled(d: screw, depth: screwLength, tip: 118)
                    .placed(on: Plane(at: [0, depth / 2, axis], facing: .back))
            }
    }

    var plate: some Solid {
        Box(width, depth, thickness)
            .fillet(2, edges: .vertical)
            .fillet(rounding, edges: .top)
            .cut(on: .top) {
                Slot(10, 5).at(x: 10 - width / 2)
                Slot(10, 5).at(x: width / 2 - 10)
            }
    }

    var dome: some Solid {
        Arch(housing, h: axis)
            .extruded(h: depth)
            .placed(on: Plane(at: [0, depth / 2, 0], facing: .front))
            .fillet(axis, edges: .front.excluding(.bottom))
            .fillet(rounding, edges: .back.excluding(.bottom))
    }
}
