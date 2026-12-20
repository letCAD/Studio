import Shapes

// A push-in cover for a 5 mm hole, like the ones that hide cam-lock screws in flat-pack furniture.
// A domed head sits on the panel, the stem below it grips the hole with four ribs and a split
// that lets it squeeze in. The panel's face is z = 0.
struct Plug: Solid {
    // code2cad: 3...12 Hole: Diameter
    var hole: Double = 5
    // code2cad: 4...20 Hole: Depth
    var depth: Double = 12

    // code2cad: 6...25 Head: Diameter
    var headDiameter: Double = 12
    // code2cad: 0.8...4 Head: Height
    var headHeight: Double = 2
    // code2cad: 0...1 Head: Dome, as a share of the height
    var dome: Double = 0.7

    // code2cad: 3...15 Stem: Length
    var length: Double = 8
    // code2cad: 0...0.6 Stem: Rib grip, past the hole
    var grip: Double = 0.25
    // code2cad: 0...3 Stem: Ribs, in pairs
    var ribPairs: Double = 2
    // code2cad: toggle Stem: Split
    var split: Double = 1

    var stem: Double { hole - 0.2 }  // slides in, the ribs do the gripping
    var tip: Double { 1 }  // a chamfer that finds the hole

    var body: some Solid {
        Stack(.down) {
            Cylinder(d: headDiameter, h: headHeight)
                .rounded(headHeight * dome, edges: .top)
            shank
        }
    }

    // the stem with its ribs, standing on its tip
    private var shank: some Solid {
        Stack(.up) {
            Cone(d1: stem - tip, d2: stem, h: tip)
            Cylinder(d: stem, h: length - tip)
        }
        .adding {
            // each box crosses the stem, so it makes two ribs, opposite each other
            let pairs = Int(ribPairs.rounded())
            for i in 0..<pairs {
                Box(hole + 2 * grip, 0.6, length - tip)
                    .offset(z: tip)
                    .rotated(45 + 180 / Double(pairs) * Double(i))
            }
        }
        .subtracting {
            if split > 0.5 {
                Box(1, hole + 2, length * 0.6).offset(z: -0.01)
            }
        }
    }
}
