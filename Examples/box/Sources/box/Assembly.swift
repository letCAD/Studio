import LetCAD

struct BoxWithLid: Assembly {

    let wall = 2
    var width = 60   // 10...200
    var depth = 40   // 10...200
    var height = 30  // 5...150

    var body: some Assembly {
        Case(width: width, depth: depth, height: height, wall: wall)
        Lid(width: width, depth: depth, wall: wall)
            .offset(z: wall + height)
    }
}
