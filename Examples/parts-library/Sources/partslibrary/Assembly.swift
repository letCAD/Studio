import Parts

// Every part in the Parts library and letCAD's gears, one row per family. The screws, nuts and holes all follow the screw size.
struct PartsLibrary: Assembly {

    var screw = 6    // 3, 4, 5, 6, 8
    var length = 20  // 10, 12, 16, 20, 25, 30
    var pins = 2     // 2, 3, 4, 5, 6, 8
    var rail = 41.9    // 20...200

    var size: Metric { Metric(screw) }
    var spacing: Double { 3 * screw }

    var body: some Assembly {
        Screws(size: size, length: length, spacing: spacing)
        Nuts(size: size, spacing: spacing).offset(x: 3 * spacing)
        Connectors(pins: pins).offset(y: 30)
        Holes(size: size, spacing: spacing).offset(y: 75)
        Bearings().offset(y: 130)
        Extrusions(length: rail).offset(y: 330)

        SelfTappingScrews().offset(x: 180)
        Standoffs().offset(x: 250)
        Magnets().offset(x: 360)
        Servos().offset(x: 250, y: 60)
        Gears().offset(x: 275, y: 155)
        Batteries().offset(x: 250, y: 270)
        CircuitBoards().offset(x: 280, y: 340)
    }
}
