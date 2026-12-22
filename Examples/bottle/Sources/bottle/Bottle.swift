import LetCAD

struct Bottle: Solid {

    let color = "#d6d6d6"
    let shoulder = 22
    let foot = 6

    var diameter = 56  // 35...90
    var height = 140   // 60...220
    var wall = 1.6     // 0.8...3

    let neck: Neck

    var neckStart: Double { height - neck.height }

    // x from the axis, y up
    var halfSection: Outline {
        let r = diameter / 2
        return Outline(from: [0, 0],
                       .line(to: [r, 0]),
                       .line(to: [r, neckStart - shoulder]),
                       .curve([r, neckStart - shoulder / 3], [neck.radius, neckStart - shoulder / 2], to: [neck.radius, neckStart]),
                       .line(to: [neck.radius, height]),
                       .line(to: [0, height]))
    }

    var body: some Solid {
        Revolved(halfSection)
            .rounded(foot, edges: .bottom.and(.circles))
            .hollow(wall: wall, open: .top)
            .rotated(75)  // its seam away from where the thread starts
            .offset(z: -neckStart)  // the thread turns the same way at any height, so the cap fits
            .threaded(core: neck.radius, depth: neck.threadDepth, pitch: neck.pitch,
                      from: neck.threadFrom, to: neck.threadTo)
            .offset(z: neckStart)
    }
}
