import LetCADParts

struct Housing: Solid {

    let color = "#5b8ec4"
    let wall = 2

    // 40...150
    var width = 70
    // 30...120
    var depth = 50
    // 15...80
    var height = 28

    var screws = Screws()  // set by the Model

    var outerWidth: Double { width + 2 * wall }
    var outerDepth: Double { depth + 2 * wall }
    var top: Double { height + wall }

    // in the inside corners, reaching a little into both walls
    var posts: [SIMD2<Double>] {
        let inset = screws.postDiameter / 2 - 0.5
        return Pattern.corners(width - 2 * inset, depth - 2 * inset)
    }

    // where the floor is bolted to the rail
    var mountHoles: [SIMD2<Double>] { Pattern.row(2, spacing: width * 0.6) }

    var body: some Solid {
        Box(outerWidth, outerDepth, top)
            .rounded(3, edges: .vertical)
            .hollow(wall: wall, open: .top)
            .adding { Cylinder(d: screws.postDiameter, h: top).at(posts) }
            .subtracting {
                Hole.insert(screws.thread).at(posts).offset(z: top)
                Hole.clearance(Extrusion.bolt, depth: wall).at(mountHoles).offset(z: wall)
            }
            .cut(on: .front, from: .bottom) { USBC.cutout().at(y: wall + 6) }
            .cut(on: .back, from: .bottom) { JST(.xh, pins: 4).cutout().at(y: wall + 8) }
    }
}
