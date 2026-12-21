import LetCADParts

// The screws that hold the lid: button heads into heat-set inserts in the housing's corner posts.
// Every hole, post and screw below is sized from this one choice, with the parts' standard sizes.
struct Screws {
    // code2cad: 3, 4, 5 Screws: Size
    var size: Double = 3
    // code2cad: 1.5...4 Screws: Wall around the insert
    var post: Double = 2

    var thread: Metric { Metric(size) }
    var insert: HeatSetInsert { HeatSetInsert(thread) }
    var postDiameter: Double { (HeatSetInsert.sizes(thread)?.outer ?? thread.diameter * 1.5) + 2 * post }
    var head: SocketHeadScrew.Head { ButtonHeadScrew.head(thread) ?? SocketHeadScrew.head(thread) }

    // the longest standard screw that goes through the lid under its head and no deeper than the insert
    func length(lid: Double) -> Double { ScrewLength.longest(upTo: lid - head.height + insert.length) }
}
