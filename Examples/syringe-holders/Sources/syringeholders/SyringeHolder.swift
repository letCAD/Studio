import LetCAD

struct SyringeHolder: Solid {

    var bore = 24.6  // 10...40
    var sideWall = 4.7  // 4.5...10
    var backWall = 6.7  // 4.5...15
    var spineDepth = 9.0  // 4...15
    var floor = 5.0  // 1...10
    var baseHeight = 12.0  // 8...30
    var openingHeight = 26.0  // 5...80
    var collarHeight = 17.0  // 6...30
    var rounding = 2.0  // 0.5...2.3

    var width: Double { bore + 2 * sideWall }
    var depth: Double { backWall + bore + sideWall }
    var height: Double { collarBottom + collarHeight }
    var collarBottom: Double { baseHeight + openingHeight }

    var body: some Solid {
        Group {
            Box(width, depth, baseHeight) // base
            Box(width, spineDepth, height).offset(y: (spineDepth - depth) / 2)  // spine
            Box(width, depth, collarHeight) // collar
                .fillet(width / 2 - 1, edges: .vertical.and(.back))
                .offset(z: collarBottom)
        }
        .hole(bore, on: .top, at: (0, (backWall - sideWall) / 2), depth: .mm(height - floor))  // syringe
        .fillet(rounding, edges: .all.excluding(.within(z: -1...floor + 0.1)))  // the floor stays flat
        .color("#000000")
        .material(.pla)
    }
}
