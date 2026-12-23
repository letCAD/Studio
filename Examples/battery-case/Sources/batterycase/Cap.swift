import LetCAD

// The lip below it slides into the cup.
struct Cap: Solid {

    let color = "#0433ff"
    let material = Material.petg
    let fit = 0.2
    var lipDepth = 6   // 2...15
    var lipWall = 1.2  // 0.8...3

    // the room inside
    let radius, height, wall: Double

    var body: some Solid {
        let lip = radius - fit

        Stack(.up) {
            Cylinder(r: lip, h: lipDepth)
            Cylinder(r: radius + wall, h: height + wall)
        }
        .subtracting {
            Cylinder(r: lip - lipWall, h: lipDepth + height + 1).offset(z: -1)
        }
        .chamfered(0.8, edges: .top)
        .cut(on: .top, depth: .mm(labelDepth)) {
            Text("D CELL", size: radius * 0.45)
        }
        .offset(z: -lipDepth)
    }
}
