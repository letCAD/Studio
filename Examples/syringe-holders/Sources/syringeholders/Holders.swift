import LetCAD

struct Holders: Assembly {

    var body: some Assembly {
        SyringeHolder()
        HS03Holder().offset(x: 50)
        Variant3Holder().offset(x: 100)
    }
}
