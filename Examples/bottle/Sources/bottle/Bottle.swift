import LetCAD

struct Bottle: Solid {

    let color = "#d6d6d6"
    let shoulder = 22
    let foot = 6
    let neckDiameter = 28
    let neckHeight = 16
    let pitch = 3
    let threadDepth = 1.2

    // 35...90
    var diameter = 56
    // 60...220
    var height = 140
    // 0.8...3
    var wall = 1.6

    var smooth = false  // without the thread, for a quick draft; set by the Model

    var neckRadius: Double { neckDiameter / 2 }
    var neckStart: Double { height - neckHeight }
    var threadFrom: Double { neckStart + 2 }
    var threadTo: Double { height - 2 }

    // x from the axis, y up
    var halfSection: Outline {
        let r = diameter / 2
        return Outline(from: [0, 0],
                       .line(to: [r, 0]),
                       .line(to: [r, neckStart - shoulder]),
                       .curve([r, neckStart - shoulder / 3], [neckRadius, neckStart - shoulder / 2], to: [neckRadius, neckStart]),
                       .line(to: [neckRadius, height]),
                       .line(to: [0, height]))
    }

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
