import LetCAD

struct CoinCase: Assembly {

    let wall = 2
    var clearance = 2.0  // 0...5
    var split = 0.7      // 0.3...0.9

    var coins = Coins()

    var radius: Double { coins.radius + clearance }
    var height: Double { coins.height + clearance }

    var body: some Assembly {
        coins.offset(z: wall).ghost()  // yours, not printed
        Cup(radius: radius, height: height * split, wall: wall)
        Cap(radius: radius, height: height * (1 - split), wall: wall)
            .offset(z: wall + height * split)
    }
}
