import LetCAD

// The lip below it slides into the cup.
struct Cap: Solid {

    let color = "#e8994a"
    let fit = 0.2
    var lipDepth = 6   // 2...15
    var lipWall = 1.2  // 0.8...3

    // the room inside
    let radius: Double
    let height: Double
    let wall: Double

    var body: some Solid {
        let lip = radius - fit

        Stack(.up) {
            Cylinder(r: lip, h: lipDepth)
            Cylinder(r: radius + wall, h: height + wall)
        }
        .offset(z: -lipDepth)
        .subtracting {
            Cylinder(r: lip - lipWall, h: lipDepth + height + 1).offset(z: -lipDepth - 1)
        }
        .chamfered(0.8, edges: .top)
        .cut(on: .top, depth: .mm(labelDepth)) {
            Text("LSH20", size: radius * 0.45)
        }
    }
}
