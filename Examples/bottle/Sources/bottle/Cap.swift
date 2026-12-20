import Shapes

// The screw cap: a knurled cylinder with the thread's groove inside, the name engraved on top and a loop to
// clip it to a bag. The threads are fixed to z = 0, so the groove drawn at the bottle's height fits its thread.
struct Cap {
    // code2cad: 1...4 Cap: Wall
    var wall: Double = 2
    // code2cad: 1...4 Cap: Top
    var top: Double = 2.4
    // code2cad: 0.1...0.8 Cap: Fit on the thread
    var fit: Double = 0.3
    // code2cad: 0, 12, 18, 24, 36 Cap: Grip ribs
    var ribs: Double = 24
    // code2cad: toggle Cap: Loop
    var loop: Double = 1
    // code2cad: color
    var color = "#e8994a"

    func hole(_ b: Bottle) -> Double { b.neckRadius + fit }
    func outerRadius(_ b: Bottle) -> Double { hole(b) + b.threadDepth + wall }
    func bottom(_ b: Bottle) -> Double { b.neckStart + 1 }  // a little above the shoulder

    @SolidBuilder func body(_ b: Bottle, threaded: Bool = true) -> some Solid {
        let r = outerRadius(b)
        let height = b.height - bottom(b) + top
        let ribCount = Int(ribs.rounded())

        Cylinder(r: r, h: height)
            .adding {
                // each box crosses the cap, so it makes two ribs
                for i in 0..<ribCount / 2 {
                    Box(2 * r + 1.2, 1.2, height - 1.5).rotated(360 / Double(ribCount) * Double(i))
                }
            }
            .chamfered(0.8, edges: .top)
            .offset(z: bottom(b))
            .subtracting {
                let groove = Cylinder(r: hole(b), h: b.height - bottom(b) + 1).offset(z: bottom(b) - 1)
                if threaded {
                    groove.rotated(75).threaded(core: hole(b), depth: b.threadDepth, pitch: b.pitch,
                                                from: b.threadFrom - 0.5, to: b.threadTo + 0.5)
                } else {
                    groove
                }
            }
            // a lead-in on the rim the cut just made, to find the thread
            .chamfered(0.6, edges: .new.and(.bottom).and(.circles))
            .cut(on: .top, depth: 0.5) {
                Text("c2c", size: r * 0.6)
            }
        if loop > 0.5 {
            let base = b.height + top - 1
            // an arch over the lettering, its feet sunk into the top
            Swept(Circle(d: 3), along: .smooth([[-r * 0.75, 0, base], [-r * 0.6, 0, base + 8], [0, 0, base + 12],
                                                [r * 0.6, 0, base + 8], [r * 0.75, 0, base]]))
        }
    }
}
