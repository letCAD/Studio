// The sizes the cup and the cap agree on. Neither part knows about the other: both read this.
// Driving sizes are stored and get a slider. Derived sizes are computed, so they follow the battery.
struct Enclosure {
    var battery = Battery()

    // code2cad: 0...5 Case: Clearance around the battery
    var clearance: Double = 2
    // code2cad: 1...4 Case: Wall
    var wall: Double = 2
    // code2cad: advanced 0.3...0.9 Case: Where the cap starts, from the bottom
    var split: Double = 0.7
    // code2cad: advanced 0...0.5 Case: Slip fit
    var fit: Double = 0.2

    // inside: the battery plus clearance around it and above it
    var innerRadius: Double { battery.radius + clearance }
    var innerHeight: Double { battery.height + clearance }

    // outside: the wall around that
    var outerRadius: Double { innerRadius + wall }

    // where the cup ends and the cap begins
    var splitHeight: Double { innerHeight * split }
}
