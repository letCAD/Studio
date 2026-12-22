import OCCTSwift

// A box with a lid that sits in a recess. All sizes in mm
struct Model {
    var box = Box()
    var lid = Lid()
    var contents = Contents()
}

extension Model {
    // each part describes itself, here they are put in place
    func build(draft: Bool) throws -> Assembly {
        var a = Assembly()
        let body = try box.shape(&a.notes)
        let cover = try need(lid.shape(for: box).translated(by: Point(0, 0, box.top)), "placing the lid")
        let inside = try need(contents.shape(for: box).translated(by: Point(0, 0, box.wall)), "placing the contents")
        a.parts = [("box", body), ("lid", cover)]
        a.references = [("contents", inside)]
        a.clashes = [("lid / box", cover, body), ("contents / box", inside, body)]
        a.info = ["Outside \(mm(box.outerWidth)) x \(mm(box.outerDepth)) x \(mm(box.top + lid.height)) mm"]
        return a
    }
}

struct Assembly {
    var parts: [(name: String, shape: Shape)] = []
    var references: [(name: String, shape: Shape)] = []
    var clashes: [(name: String, a: Shape, b: Shape)] = []
    var notes: [String] = []
    var info: [String] = []
}
