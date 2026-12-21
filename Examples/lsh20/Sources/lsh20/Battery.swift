import LetCAD

// Saft LSH20, a 3.6 V lithium D cell, standing upright on its minus end.
// Sizes from Saft's datasheet, at their largest, so the case fits every cell.
struct Battery: Solid {
    // code2cad: 20...40 Battery: Diameter
    var diameter: Double = 33.3  // 33.1 ± 0.2
    // code2cad: 40...80 Battery: Height
    var height: Double = 61.5  // with the plus button
    // code2cad: color
    var color = "#1a9661"

    // the plus button on top
    var buttonDiameter: Double { 8 }
    var buttonHeight: Double { 2.1 }

    var radius: Double { diameter / 2 }

    var body: some Solid {
        Stack(.up) {
            Cylinder(d: diameter / 2.0, h: 0.5)
            Cylinder(d: diameter, h: height - buttonHeight)
            .rounded(2)
            Cylinder(d: buttonDiameter, h: buttonHeight)
            .rounded(1, edges: .top)

        }
    }
}
