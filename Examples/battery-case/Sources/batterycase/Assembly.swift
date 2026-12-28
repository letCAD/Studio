import LetCAD

struct BatteryCase: Assembly {

    let wall = 2
    var clearance = 2.0  // 0...5
    var split = 0.7      // 0.3...0.9

    var battery = Battery()

    var radius: Double { battery.radius + clearance }
    var height: Double { battery.height + clearance }

    var body: some Assembly {
        battery.offset(z: wall).ghost()  // bought, not printed
        Cup(radius: radius, height: height * split, wall: wall)
        Cap(radius: radius, height: height * (1 - split), wall: wall)
            .offset(z: wall + height * split)
    }
}
