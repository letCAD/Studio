import Foundation
import LetCAD

// The screw cap, standing on its rim. Its groove fits the thread of the neck.
struct Cap: Solid {

    let color = "#000000"
    let wall = 2
    let top = 2.4
    let gap = 1  // left between the rim and the shoulder

    var fit = 0.3  // 0.1...0.8
    var ribs = 24  // 12, 18, 24, 36

    let neck: Neck

    var hole: Double { neck.radius + fit }
    var outerRadius: Double { hole + neck.threadDepth + wall }
    var height: Double { neck.height - gap + top }

    var body: some Solid {
        Cylinder(r: outerRadius, h: height)
            .adding {
                Box(2 * outerRadius + 1.2, 1.2, height - 1.5)
                    .repeated(ribs / 2, over: 180)
            }
            .chamfered(0.8, edges: .top)
            .subtracting { groove }
            // a lead-in, to find the thread
            .chamfered(0.6, edges: .new.and(.bottom).and(.circles))
            .cut(on: .top, depth: 0.5) { Text("c2c", size: outerRadius * 0.6) }
        loop
    }

    var groove: some Solid {
        Cylinder(r: hole, h: neck.height)
            .rotated(75)
            .threaded(core: hole, depth: neck.threadDepth, pitch: neck.pitch,
                      from: neck.threadFrom - 0.5, to: neck.threadTo + 0.5)
            .offset(z: -gap)
    }

    // to clip it to a bag
    var loop: some Solid {
        let arch = (0...16).map { i -> SIMD3<Double> in
            let t = Double(i) / 16
            return [outerRadius * 0.75 * (2 * t - 1), 0, height - 1 + 12 * sin(.pi * t).squareRoot()]
        }
        return Swept(Circle(d: 3), along: .lines(arch))
    }
}
