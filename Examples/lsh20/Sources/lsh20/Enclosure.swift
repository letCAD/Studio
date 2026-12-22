import LetCAD

// The sizes the cup and the cap share.
struct Enclosure {

    let split = 0.7  // where the cap starts, from the bottom
    let fit = 0.2

    // 0...5
    var clearance = 2
    // 1...4
    var wall = 2

    var battery = Battery()

    var innerRadius: Double { battery.radius + clearance }
    var innerHeight: Double { battery.height + clearance }
    var outerRadius: Double { innerRadius + wall }
    var splitHeight: Double { innerHeight * split }
}
