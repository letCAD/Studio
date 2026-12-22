import LetCAD

// The bottle: a half section turned around the Z axis, rounded at the foot, hollowed and threaded at the neck.
// It stands on z = 0.
struct Bottle: Solid {
    // 30...90
    var diameter: Double = 56
    // 60...220
    var height: Double = 140
    // 5...40
    var shoulder: Double = 22
    // 0.8...3
    var wall: Double = 1.6
    // 0...12 Foot rounding
    var foot: Double = 6
    var color: Color = "#d6d6d6"

    // 20, 24, 28, 33, 38 Neck: Diameter
    var neckDiameter: Double = 28
    // 10...25 Neck: Height
    var neckHeight: Double = 16
    // 2, 2.5, 3, 4 Neck: Thread pitch
    var pitch: Double = 3

    var smooth = false  // without the thread, for a quick draft; set by the Model

    var threadDepth: Double { 1.2 }
    var neckRadius: Double { neckDiameter / 2 }
    var neckStart: Double { height - neckHeight }  // where the neck meets the shoulder
    var threadFrom: Double { neckStart + 2 }
    var threadTo: Double { height - 2 }

    // drawn as you would on paper: x from the axis, y up
    var halfSection: Outline {
        let r = diameter / 2
        return Outline(from: [0, 0],
                       .line(to: [r, 0]),
                       .line(to: [r, neckStart - shoulder]),
                       .curve([r, neckStart - shoulder / 3], [neckRadius, neckStart - shoulder / 2], to: [neckRadius, neckStart]),
                       .line(to: [neckRadius, height]),
                       .line(to: [0, height]))
    }

    // the outside alone, to measure what it holds
    var outside: some Solid { Revolved(halfSection) }

    var body: some Solid {
        let shell = outside
            .rounded(foot, edges: .bottom.and(.circles))
            .hollow(wall: wall, open: .top)
        if smooth {
            shell
        } else {
            // turned so the revolved seam is away from where the thread starts
            shell.rotated(75).threaded(core: neckRadius, depth: threadDepth, pitch: pitch, from: threadFrom, to: threadTo)
        }
    }
}
