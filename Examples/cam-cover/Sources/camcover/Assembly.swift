import LetCAD

// The cover, on a piece of panel with its cam lock to try the fit.
struct CoverOnPanel: Assembly {

    var cover = CamCover()

    var body: some Assembly {
        let panel = Panel(hole: cover.hole, depth: cover.depth)

        cover
        panel.offset(z: -panel.thickness).ghost()  // the head sits on its face
    }
}
