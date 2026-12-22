import LetCAD

struct BottleWithCap: Assembly {

    var bottle = Bottle()

    var body: some Assembly {
        let cap = Cap(bottle: bottle)

        bottle
        cap.offset(z: bottle.neckStart + cap.gap)
    }

    var info: [String] { ["Holds about \(Int(bottle.room / 1000)) ml"] }
}
