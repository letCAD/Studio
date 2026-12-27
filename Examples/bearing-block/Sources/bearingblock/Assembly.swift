import Parts

// Holds a shaft above a surface. The bearing and the screws come from the Parts library.
struct BearingBlock: Assembly {

    var shaft = 8   // 8, 10, 12, 15
    var screw = 4   // 4, 5, 6
    var axis = 22   // 20...50

    var body: some Assembly {
        let bearing = Bearing(Bearing.Size.allCases.first { $0.dimensions.bore == shaft } ?? .b608)
        let block = Block(bearing: bearing.type, screw: Metric(screw), axis: axis)

        block
        bearing
            .offset(z: -bearing.width)
            .placed(on: block.front)
            .ghost()
            .color("#919191")
        SocketHeadScrew(Metric(screw), length: 20)
            .at(Pattern.row(2, spacing: block.screwSpacing))
            .offset(z: block.thickness)
            .ghost("screws")
            .color("#919191")
    }
}
