import Parts

// The right finger. Its pivot on the gear arm is at the origin. It prints without supports lying on its top.
struct Finger: Solid {

    let color = "#d9603b"
    let thickness = 6
    let jaw = 10    // how thick it is behind the pad
    let start = 13  // where the jaw starts, past the end of the arm

    let links: Linkage
    let length, height: Double

    // the pads touch in the middle when the arms are at their closed angle
    var pad: Pad { Pad(face: -links.gear.x - links.swing(at: links.closed).x, start: start, length: length, height: height, top: thickness) }
    var middle: Double { -start - length / 2 }  // of the pad, along the finger

    var outline: some Profile {
        let back = pad.back, r = links.eye / 2

        return Outline([[0, 0], [back + r + 1.5, -start - 9], [back + jaw + 2, -start - 12], links.between])
            .offset(by: r)
            .adding { Rectangle(jaw, length).at(x: back + jaw / 2, y: middle) }
            .fillet(1)
    }

    var body: some Solid {
        let post = links.gap + links.bearingTop
        let pivots: [SIMD2<Double>] = [[0, 0], links.between]

        outline.extruded(h: thickness)
            .chamfer(0.8, edges: .top)
            .adding {
                Rectangle(jaw, length).fillet(2).at(x: pad.back + jaw / 2, y: middle)
                    .extruded(h: height - 1).offset(z: thickness - height)
                Cylinder(d: 5, h: post).at(pivots).offset(z: -post)  // stand on the bearings' inner rings
            }
            .subtracting {
                pad.key(play: 0.15).extruded(h: height).offset(z: thickness - height + pad.floor)
                Cylinder(d: Metric.m3.tapDrill, h: post + thickness - 1.2 + 1).at(pivots).offset(z: -post - 1)
            }
    }
}

// The soft part that touches things, in TPU. It slides into the finger from the top, so it can be changed.
struct Pad: Solid {

    let color = "#33363b"
    let thickness = 5
    let floor = 2  // of the finger's slot, for the pad to stand on

    static let notch = 3  // how deep the groove for round things is, and half its width

    let face, start, length, height, top: Double

    var back: Double { face + thickness }
    var middle: Double { -start - length / 2 }

    // wider at the end, so it can't pull out
    func key(play: Double) -> some Profile {
        Outline([[back - 1, middle - 2.6 - play], [back, middle - 3 - play], [back + 3 + play, middle - 4.2 - play],
                 [back + 3 + play, middle + 4.2 + play], [back, middle + 3 + play], [back - 1, middle + 2.6 + play]])
    }

    var outline: some Profile {
        let ribs: Int = Int((length / 2 - Self.notch - 2) / 2.5)

        return Rectangle(thickness, length).at(x: face + thickness / 2, y: middle)
            .subtracting {
                Rectangle(Self.notch * 2.0.squareRoot(), Self.notch * 2.0.squareRoot()).rotated(45).at(x: face, y: middle)
                for i in 0..<ribs {
                    for side in [-1.0, 1.0] {
                        Rectangle(1, 1).rotated(45).at(x: face, y: middle + side * (Self.notch + 2 + i * 2.5))
                    }
                }
            }
    }

    var body: some Solid {
        outline.extruded(h: height).offset(z: top - height)
            .adding { key(play: 0).extruded(h: height - floor).offset(z: top - height + floor) }
    }

    // The thickest bar that lies in both grooves: a thin one on their sides, a thicker one on their edges
    static func holds(_ opening: Double) -> Double {
        let half = opening / 2
        return half < notch ? (half + notch) * 2.0.squareRoot() : 2 * (half * half + notch * notch).squareRoot()
    }
    func holds(_ opening: Double) -> Double { Self.holds(opening) }
}
