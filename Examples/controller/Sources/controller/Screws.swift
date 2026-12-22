import LetCADParts

// The screws that hold the lid. Every hole and post follows their size.
struct Screws {

    let post = 2  // the wall around the insert

    // 3, 4, 5
    var size = 3

    var thread: Metric { Metric(size) }
    var insert: HeatSetInsert { HeatSetInsert(thread) }
    var postDiameter: Double { (HeatSetInsert.sizes(thread)?.outer ?? thread.diameter * 1.5) + 2 * post }
    var head: SocketHeadScrew.Head { ButtonHeadScrew.head(thread) ?? SocketHeadScrew.head(thread) }

    // the longest standard screw that goes no deeper than the insert
    func length(lid: Double) -> Double { ScrewLength.longest(upTo: lid - head.height + insert.length) }
}
