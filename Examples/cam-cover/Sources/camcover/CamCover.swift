import Shapes

// A snap-in cover for the cam lock of flat-pack furniture, the kind that came loose in the bag: a flat domed head on
// the panel, and a split skirt below it whose barb clicks under the rim of the cam's hole. The panel's face is z = 0.
struct CamCover: Solid {
    // code2cad: 12, 15, 20, 25 Cam: Hole diameter
    var hole: Double = 12
    // code2cad: 2...6 Cam: Depth down to the cam
    var depth: Double = 4.9

    // code2cad: 14...32 Cover: Diameter
    var diameter: Double = 19.25
    // code2cad: 0.8...3 Cover: Height
    var height: Double = 2.1

    // code2cad: 0...0.6 Clip: Barb
    var barb: Double = 0.25
    // code2cad: 0.6...2 Clip: Wall
    var wall: Double = 1.2
    // code2cad: 2, 4, 6 Clip: Slots
    var slots: Double = 4

    // code2cad: color
    var color = "#f2efe8"

    var skirt: Double { hole / 2 - 0.1 }  // slides in, the barb does the holding
    var length: Double { depth - 0.3 }  // stops short of the cam

    // half a section, x from the axis and y up: the skirt, the barb with a slope to find the hole, and the domed head
    var halfSection: Outline {
        let inside = skirt - wall, r = diameter / 2
        return Outline(from: [inside, -length],
                       .line(to: [skirt - 0.3, -length]),
                       .line(to: [skirt + barb, -length + 0.8]),
                       .line(to: [skirt, -length + 1.4]),
                       .line(to: [skirt, 0]),
                       .line(to: [r, 0]),
                       .line(to: [r, height * 0.4]),
                       .curve([r, height], [r * 0.5, height], to: [0, height]),
                       .line(to: [0, 0]),
                       .line(to: [inside, 0]))
    }

    var body: some Solid {
        Revolved(halfSection)
            .subtracting {
                // each box crosses the skirt, so it makes two slots: the skirt squeezes in, then springs back
                let pairs = Int(slots.rounded()) / 2
                for i in 0..<pairs {
                    Box(diameter, 1.2, length * 0.8).offset(z: -length - 0.01).rotated(180 / Double(pairs) * Double(i))
                }
            }
    }
}
