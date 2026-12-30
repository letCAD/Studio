import LetCAD

struct Variant3Holder: Solid {

    var body: some Solid {
        SyringeHolder(
            bore: 22,
            sideWall: 4,
            backWall: 6,
            spineDepth: 12,
            floor: 6,
            baseHeight: 8,
            openingHeight: 56,
            collarHeight: 16,
            rounding: 1
        )
    }
}
