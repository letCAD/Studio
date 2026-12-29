import LetCAD

// Two gears run together when they have the same module, their helix angles are opposite, and their shafts are
// `distance(to:)` apart.
struct HelicalGear: Solid {

    let color = "#d9a441"
    let hub = 4  // around the bore

    var teeth: Int = 28  // 17...60
    var module = 2       // 1, 1.5, 2, 2.5, 3
    var width = 12       // 5...30
    var helix = 20       // -30...30
    var bore = 8         // 3...12
    var play = 0.1       // 0...0.3

    var body: some Solid {
        let gear = Gear(teeth: teeth, module: module, play: play)
        let inside = bore + 2 * hub, outside = gear.root - 4 * module

        gear.extruded(h: width, helix: helix)
            .subtracting {
                Cylinder(d: bore, h: width + 2).offset(z: -1)
                if outside > inside + 4 {  // a thinner middle, when there is room for one
                    let recess = Circle(d: outside).subtracting { Circle(d: inside) }.extruded(h: width / 4 + 1)
                    recess.offset(z: -1)
                    recess.offset(z: width * 3 / 4)
                }
            }
    }
}
