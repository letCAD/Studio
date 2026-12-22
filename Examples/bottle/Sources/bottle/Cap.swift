import Foundation
import LetCAD

// The screw cap, drawn where it sits on the bottle, so its groove fits the thread.
struct Cap: Solid {

    let color = "#000000"
    let wall = 2
    let top = 2.4

    // 0.1...0.8
    var fit = 0.3
    // 12, 18, 24, 36
    var ribs = 24

    var bottle = Bottle()  // set by the Model
    var smooth = false  // without the groove, for a quick draft

    var hole: Double { bottle.neckRadius + fit }
    var outerRadius: Double { hole + bottle.threadDepth + wall }
    var bottom: Double { bottle.neckStart + 1 }  // a little above the shoulder
    var height: Double { bottle.height - bottom + top }

    var body: some Solid {
        Cylinder(r: outerRadius, h: height)
            .adding {
                // each box crosses the cap, so it makes two ribs
                for i in 0..<ribs / 2 {
                    Box(2 * outerRadius + 1.2, 1.2, height - 1.5).rotated(360 / ribs * i)
                }
            }
            .chamfered(0.8, edges: .top)
            .offset(z: bottom)
            .subtracting { groove }
            // a lead-in on the rim the cut just made, to find the thread
            .chamfered(0.6, edges: .new.and(.bottom).and(.circles))
            .cut(on: .top, depth: 0.5) { Text("c2c", size: outerRadius * 0.6) }
        loop
    }

    @SolidBuilder private var groove: some Solid {
        let inside = Cylinder(r: hole, h: bottle.height - bottom + 1).offset(z: bottom - 1)
        if smooth {
            inside
        } else {
            inside.rotated(75).threaded(core: hole, depth: bottle.threadDepth, pitch: bottle.pitch,
                                        from: bottle.threadFrom - 0.5, to: bottle.threadTo + 0.5)
        }
    }

    // An arch to clip it to a bag, its feet sunk into the top. Straight pieces, as a .smooth path doesn't mesh closed yet
    private var loop: some Solid {
        let arch = (0...16).map { i -> SIMD3<Double> in
            let t = Double(i) / 16
            return [outerRadius * 0.75 * (2 * t - 1), 0, bottle.height + top - 1 + 12 * sin(.pi * t).squareRoot()]
        }
        return Swept(Circle(d: 3), along: .lines(arch))
    }
}
