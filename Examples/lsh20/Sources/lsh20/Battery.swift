import LetCAD

// A lithium D cell, at the largest sizes in Saft's datasheet.
struct Battery: Solid {

    let color = "#1a9661"
    let buttonDiameter = 8
    let buttonHeight = 2.1

    // 20...40
    var diameter = 33.3
    // 40...80
    var height = 61.5

    var radius: Double { diameter / 2 }

    var body: some Solid {
        Stack(.up) {
            Cylinder(d: radius, h: 0.5)
            Cylinder(d: diameter, h: height - buttonHeight)
                .rounded(2)
            Cylinder(d: buttonDiameter, h: buttonHeight)
                .rounded(1, edges: .top)
        }
    }
}
