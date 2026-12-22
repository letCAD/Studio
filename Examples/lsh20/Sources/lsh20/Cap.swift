import LetCAD

// The cap, with a lip below it that slides into the cup.
struct Cap: Solid {

    let color = "#e8994a"
    let top = 2

    // 2...15
    var lipDepth = 6
    // 0.8...3
    var lipWall = 1.2

    var enclosure = Enclosure()  // set by the Model

    var lip: Double { enclosure.innerRadius - enclosure.fit }
    var shell: Double { enclosure.innerHeight + top - enclosure.splitHeight }  // above the lip

    var body: some Solid {
        Stack(.up) {
            Cylinder(r: lip, h: lipDepth)
            Cylinder(r: enclosure.outerRadius, h: shell)
        }
        .subtracting {
            Cylinder(r: lip - lipWall, h: lipDepth + shell - top + 1).offset(z: -1)
        }
        .chamfered(0.8, edges: .top)
        .cut(on: .top, depth: .mm(labelDepth)) {
            Text("LSH20", size: enclosure.innerRadius * 0.45)
        }
    }

    var notes: [String] {
        let room = lip - lipWall - enclosure.battery.radius
        return room < 0 ? ["The cap's lip is \(mm(-room)) mm into the battery: more clearance or a thinner lip"] : []
    }
}
