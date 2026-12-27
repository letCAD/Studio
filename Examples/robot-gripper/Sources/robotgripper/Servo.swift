import Parts

// An MG90S or one of its many copies, which differ by a few tenths: measure yours. Its shaft is at the origin, its body goes
// to the back, and the top of its tabs is at z = 0, against the base.
struct Servo: Solid {

    let length = 22.8, width = 12.2, height = 18.5  // the height up to the tabs
    let tab = 2.5
    let above = 3.5       // of the body, above the tabs
    let boss = 7.5        // the top of the round part the shaft comes out of
    let shaft = 11        // and of the shaft
    let toEnd = 5.9       // from the shaft to the front
    let hornAt = 7.7

    let horn = Horn()

    var middle: Double { length / 2 - toEnd }
    var screws: [SIMD2<Double>] { [[0, middle - 14], [0, middle + 14]] }

    var body: some Solid {
        Box(width, length, height + tab + above).offset(y: middle, z: -height - tab)
            .adding {
                Box(width, 32.4, tab).offset(y: middle, z: -tab)
                Cylinder(d: 11.6, h: boss)
                Cylinder(d: 5.6, h: boss).offset(y: 6)
                Cylinder(d: 4.8, h: shaft)
            }
            .subtracting { Cylinder(d: 2.2, h: tab + 2).at(screws).offset(z: -tab - 1) }
    }

    // to drop it in from below
    func opening(depth: Double) -> some Solid {
        Box(width + 0.4, length + 0.4, depth + 2).offset(y: middle, z: -1)
    }

    // The single arm that comes with it.
    struct Horn: Solid {

        let height = 4
        let blade = 1.5

        var outline: some Profile {
            Outline([[-2.8, 0], [-1.9, -16.5], [1.9, -16.5], [2.8, 0]])
                .adding {
                    Circle(d: 7)
                    Circle(d: 3.8).at(y: -16.5)
                }
        }

        var body: some Solid {
            Cylinder(d: 7, h: height)
                .adding { outline.extruded(h: blade).offset(z: height - blade) }
                .subtracting { Cylinder(d: 4.8, h: height + 2).offset(z: -1) }
        }
    }
}
