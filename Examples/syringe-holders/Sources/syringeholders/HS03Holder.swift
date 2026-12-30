import LetCAD

struct HS03Holder: Solid {

    var body: some Solid {
        SyringeHolder(
            bore: 20,
            sideWall: 4,
            backWall: 6,
            spineDepth: 10,
            floor: 6,
            baseHeight: 8,
            openingHeight: 56,
            collarHeight: 16,
            rounding: 1
        )
    }
}
