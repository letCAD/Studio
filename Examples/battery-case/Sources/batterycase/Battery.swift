import LetCAD

// A D cell, with its plus button on top.
struct Battery: Solid {

    let color = "#1a9661"
    let material = Material.aluminium6061
    let buttonHeight = 2.0

    var diameter = 34  // 20...40
    var height = 61.0    // 40...80

    var radius: Double { diameter / 2 }

    var body: some Solid {
        Stack(.up) {
            Cylinder(d: radius, h: 0.5)
            Cylinder(d: diameter, h: height - buttonHeight)
                .rounded(2)
            Cylinder(d: 8, h: buttonHeight)
                .rounded(1, edges: .top)
        }
    }
}
