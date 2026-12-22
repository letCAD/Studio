import LetCAD

// Snaps over a cam lock in flat-pack furniture. The head stands on z = 0, the skirt goes down.
struct CamCover: Solid {

    let color = "#f2efe8"
    let height = 2.1
    let wall = 1.2

    var hole = 12         // 12, 15, 20, 25
    var depth = 4.9       // 2...6
    var diameter = 19.25  // 14...32
    var barb = 0.25       // 0...0.6

    var skirt: Double { hole / 2 - 0.1 }  // slides in, the barb does the holding
    var length: Double { depth - 0.3 }  // stops short of the cam

    // x from the axis, y up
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
                // each box crosses the skirt, so it makes two slots
                Box(diameter, 1.2, length * 0.8)
                    .offset(z: -length - 0.01)
                    .repeated(2, over: 180)
            }
    }
}
