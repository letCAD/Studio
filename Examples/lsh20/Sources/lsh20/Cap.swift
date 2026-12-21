import LetCAD

// The cap, with a lip below it that slides into the cup. It stands on the bottom of its lip at z = 0.
struct Cap: Solid {
    // code2cad: 1...5 Cap: Top
    var top: Double = 2
    // code2cad: 2...15 Cap: Lip depth
    var lipDepth: Double = 6
    // code2cad: 0.8...3 Cap: Lip wall
    var lipWall: Double = 1.2
    // code2cad: toggle Cap: Engraved label
    var label: Double = 1
    // code2cad: color
    var color = "#e8994a"

    var enclosure = Enclosure()  // the sizes it shares with the cup, set by the Model

    var lip: Double { enclosure.innerRadius - enclosure.fit }
    var shell: Double { enclosure.innerHeight + top - enclosure.splitHeight }  // above the lip

    var body: some Solid {
        Stack(.up) {
            Cylinder(r: lip, h: lipDepth)
            Cylinder(r: enclosure.outerRadius, h: shell)
        }
        .subtracting {
            // open at the bottom, closed by the top
            Cylinder(r: lip - lipWall, h: lipDepth + shell - top + 1).offset(z: -1)
        }
        .chamfered(0.8, edges: .top)
        .cut(on: .top, depth: .mm(labelDepth)) {
            if label > 0.5 { Text("LSH20", size: enclosure.innerRadius * 0.45) }
        }
    }

    // the lip must not touch the battery
    var notes: [String] {
        let room = lip - lipWall - enclosure.battery.radius
        return room < 0 ? ["The cap's lip is \(mm(-room)) mm into the battery: more clearance or a thinner lip"] : []
    }
}
