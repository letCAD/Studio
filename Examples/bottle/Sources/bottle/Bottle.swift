import LetCAD

struct Bottle: Solid {

    let color = "#d6d6d6"
    let shoulder = 22
    let foot = 6
    let neckDiameter = 28
    let neckHeight = 16
    let pitch = 3
    let threadDepth = 1.2

    var diameter = 56  // 35...90
    var height = 140   // 60...220
    var wall = 1.6     // 0.8...3

    var neckRadius: Double { neckDiameter / 2 }
    var neckStart: Double { height - neckHeight }
    // up the neck, from its start
    var threadFrom: Double { 2 }
    var threadTo: Double { neckHeight - 2 }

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

    var shell: some Solid {
        outside
            .rounded(foot, edges: .bottom.and(.circles))
            .hollow(wall: wall, open: .top)
    }

    var room: Double { (outside.volume ?? 0) - (shell.volume ?? 0) }  // mm³

    var body: some Solid {
        // turned so the revolved seam is away from where the thread starts
        shell.rotated(75)
            .offset(z: -neckStart)  // the thread turns the same way at any height, so the cap fits
            .threaded(core: neckRadius, depth: threadDepth, pitch: pitch, from: threadFrom, to: threadTo)
            .offset(z: neckStart)
    }
}
