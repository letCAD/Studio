import LetCADParts
import LetCAD

// The open box, standing on its floor at z = 0: a post with an insert in each corner, USB-C at the front,
// a 4-pin JST XH at the back, and two M5 holes in the floor to bolt it to the rail's top slot.
struct Housing: Solid {
    // code2cad: 40...150 Housing: Inside width
    var width: Double = 70
    // code2cad: 30...120 Housing: Inside depth
    var depth: Double = 50
    // code2cad: 15...80 Housing: Inside height
    var height: Double = 28
    // code2cad: 1.2...4 Housing: Wall
    var wall: Double = 2
    // code2cad: color
    var color = "#5b8ec4"

    var screws = Screws()  // set by the Model

    var outerWidth: Double { width + 2 * wall }
    var outerDepth: Double { depth + 2 * wall }
    var top: Double { height + wall }

    // the posts sit in the inside corners, reaching a little into both walls so they join them
    var posts: [SIMD2<Double>] {
        let inset = screws.postDiameter / 2 - 0.5
        return Pattern.corners(width - 2 * inset, depth - 2 * inset)
    }

    // where the floor is bolted to the rail, along its top slot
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
