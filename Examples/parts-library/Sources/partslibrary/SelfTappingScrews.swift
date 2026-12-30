import Parts

// For plastic, standing on their tips. Behind them is a block sawn through the middle of the holes for the largest.
struct SelfTappingScrews: Assembly {

    let spacing = 15
    let length = 10

    var body: some Assembly {
        for (i, size) in SelfTappingScrew.Size.allCases.enumerated() {
            SelfTappingScrew(size, length: length)
                .offset(x: i * spacing, z: length)
                .part("\(size.rawValue) mm self-tapping screw")
        }
        Box(3 * spacing, 10, 12)
            .offset(y: 5)
            .subtracting {
                Hole.pilot(.d3, depth: 9).offset(x: -spacing, z: 12)
                Hole.clearance(.d3, depth: 12).offset(z: 12)
                Hole.counterbore(.d3, depth: 12).offset(x: spacing, z: 12)
            }
            .offset(x: spacing, y: 15)
            .part("self-tapping holes")
    }
}
