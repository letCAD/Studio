import LetCAD

// A stack of 2 euro coins.
struct Coins: Solid {

    let color = "#c9a227"
    let material = Material.stainlessSteel304
    let diameter = 25.75
    let thickness = 2.2

    var count = 20  // 10...40

    var radius: Double { diameter / 2 }
    var height: Double { count * thickness }

    var body: some Solid {
        Cylinder(d: diameter, h: height)
    }
}
