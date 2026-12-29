import Parts

struct BatteryCase: Assembly {

    let wall = 2
    var clearance = 2.0  // 0...5
    var split = 0.7      // 0.3...0.9

    let battery = Battery(.d)

    var radius: Double { battery.diameter / 2 + clearance }
    var height: Double { battery.height + clearance }

    var body: some Assembly {
        battery.offset(z: wall).ghost().color("#1a9661")  // bought, not printed
        Cup(radius: radius, height: height * split, wall: wall)
        Cap(radius: radius, height: height * (1 - split), wall: wall)
            .offset(z: wall + height * split)
    }
}
