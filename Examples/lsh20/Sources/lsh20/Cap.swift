import Shapes

// The cap, with a lip below it that slides into the cup.
struct Cap {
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

    @SolidBuilder func body(_ e: Enclosure) -> some Solid {
        let lip = e.innerRadius - e.fit
        let shell = e.innerHeight + top - e.splitHeight

        Stack(.up) {
            Cylinder(r: lip, h: lipDepth)
            Cylinder(r: e.outerRadius, h: shell)
        }
        .subtracting {
            // open at the bottom, closed by the top
            Cylinder(r: lip - lipWall, h: lipDepth + shell - top + 1).offset(z: -1)
        }
        .chamfered(0.8, edges: .top)
        .cut(on: .top, depth: 0.6) {
            if label > 0.5 { Text("LSH20", size: e.innerRadius * 0.45) }
        }
        .offset(z: e.splitHeight - lipDepth)
    }

    // the lip must not touch the battery
    func notes(_ e: Enclosure) -> [String] {
        let room = e.innerRadius - e.fit - lipWall - e.battery.radius
        return room < 0 ? ["The cap's lip is \(mm(-room)) mm into the battery: more clearance or a thinner lip"] : []
    }
}
