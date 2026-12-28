import LetCAD

// What the bottle and its cap agree on.
struct Neck {

    let diameter = 28
    let height = 16
    let pitch = 3
    let threadDepth = 1.2
    let threadFrom = 2  // up the neck, from its start

    var radius: Double { diameter / 2 }
    var threadTo: Double { height - 2 }
}
