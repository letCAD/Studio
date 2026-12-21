import Foundation
import LetCAD

// The screw cap: a knurled cylinder with the thread's groove inside, the name engraved on top and a loop to
// clip it to a bag. The threads are fixed to z = 0, so the cap is drawn where it sits on the bottle, and its groove
// fits the bottle's thread.
struct Cap: Solid {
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
    var color = "#000000"

    var bottle = Bottle()  // the neck it screws on, set by the Model
    var smooth = false  // without the groove, for a quick draft

    var hole: Double { bottle.neckRadius + fit }
    var outerRadius: Double { hole + bottle.threadDepth + wall }
    var bottom: Double { bottle.neckStart + 1 }  // a little above the shoulder

    var body: some Solid {
        let b = bottle
        let r = outerRadius
        let height = b.height - bottom + top
        let ribCount = Int(ribs.rounded())

        Cylinder(r: r, h: height)
            .adding {
                // each box crosses the cap, so it makes two ribs
                for i in 0..<ribCount / 2 {
                    Box(2 * r + 1.2, 1.2, height - 1.5).rotated(360 / Double(ribCount) * Double(i))
                }
            }
            .chamfered(0.8, edges: .top)
            .offset(z: bottom)
            .subtracting {
                let groove = Cylinder(r: hole, h: b.height - bottom + 1).offset(z: bottom - 1)
                if smooth {
                    groove
                } else {
                    groove.rotated(75).threaded(core: hole, depth: b.threadDepth, pitch: b.pitch,
                                                from: b.threadFrom - 0.5, to: b.threadTo + 0.5)
                }
            }
            // a lead-in on the rim the cut just made, to find the thread
            .chamfered(0.6, edges: .new.and(.bottom).and(.circles))
            .cut(on: .top, depth: 0.5) {
                Text("c2c", size: r * 0.6)
            }
        if loop > 0.5 {
            let base = b.height + top - 1
            // an arch over the lettering, its feet sunk into the top. Short straight pieces rather than a .smooth
            // path, whose sweep doesn't mesh closed yet and would fail the open-edge check
            let arch = (0...16).map { i -> SIMD3<Double> in
                let t = Double(i) / 16
                return [r * 0.75 * (2 * t - 1), 0, base + 12 * sin(.pi * t).squareRoot()]
            }
            Swept(Circle(d: 3), along: .lines(arch))
        }
    }
}
