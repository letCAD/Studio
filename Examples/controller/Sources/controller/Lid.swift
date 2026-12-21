import LetCADParts
import LetCAD

// The flat lid, standing on z = 0, with a counterbore in each corner so the button heads sit flush
struct Lid: Solid {
    // code2cad: 2...8 Lid: Thickness
    var thickness: Double = 4
    // code2cad: color
    var color = "#e8994a"

    var housing = Housing()  // set by the Model

    var body: some Solid {
        let h = housing
        Box(h.outerWidth, h.outerDepth, thickness)
            .rounded(3, edges: .vertical)
            .subtracting {
                Hole.counterbore(h.screws.thread, depth: thickness, head: .button).at(h.posts).offset(z: thickness)
            }
    }
}
