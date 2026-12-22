import LetCAD

struct BoxWithLid: Assembly {

    var width = 60   // 10...200 Inside width
    var depth = 40   // 10...200 Inside depth
    var height = 30  // 5...150 Inside height
    var wall = 2     // 0.8...6

    var body: some Assembly {
        Case(width: width, depth: depth, height: height, wall: wall)
        Contents(width: width - 4, depth: depth - 4, height: height * 0.6)
            .offset(z: wall)
            .ghost()  // shown, not printed
        Lid(width: width, depth: depth, wall: wall)
            .offset(z: wall + height)
    }
}
