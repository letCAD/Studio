import Parts

struct Bearings: Assembly {

    let spacing = 40
    let columns = 5

    var body: some Assembly {
        for (i, size) in Bearing.Size.allCases.enumerated() {
            Bearing(size)
                .offset(x: Double(i % Int(columns)) * spacing, y: Double(i / Int(columns)) * spacing)
                .part("bearing \(size.rawValue)")
        }
        for (i, size) in LinearBearing.Size.allCases.enumerated() {
            LinearBearing(size)
                .offset(x: columns * spacing, y: Double(i) * spacing)
                .part("linear bearing \(size.rawValue)")
        }
        // a block with the seat for a 608, open below for the shaft
        Box(30, 30, 10)
            .subtracting { Bearing(.b608).seat(through: 3).offset(z: 10) }
            .offset(x: (columns - 1) * spacing, y: 3 * spacing)
            .part("bearing seat")
    }
}
