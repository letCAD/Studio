import LetCAD

// The plug, with a piece of panel around it to try the fit.
struct PlugInPanel: Assembly {

    var plug = Plug()

    var body: some Assembly {
        let panel = Panel(hole: plug.hole, depth: plug.depth)

        plug
        panel.offset(z: -panel.thickness).ghost()  // the head sits on its face
    }

    var notes: [String] {
        (plug.length > plug.depth ? ["The stem is longer than the hole is deep"] : [])
            + (plug.headDiameter < plug.hole + 2 ? ["The head barely covers the hole"] : [])
    }
}
