import LetCAD

struct BottleWithCap: Assembly {

    var bottle = Bottle()

    var body: some Assembly {
        bottle
        Cap(bottle: bottle)
    }

    var info: [String] { ["Holds about \(Int(bottle.room / 1000)) ml"] }
}
