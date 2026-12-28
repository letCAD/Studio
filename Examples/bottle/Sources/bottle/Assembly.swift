import LetCAD

struct BottleWithCap: Assembly {

    var neck = Neck()

    var bottle: Bottle { Bottle(neck: neck) }
    var cap: Cap { Cap(neck: neck) }

    var body: some Assembly {
        bottle
        cap.offset(z: bottle.neckStart + cap.gap)
    }
}
