import Parts

// Turn the shaft at the bottom, and the one at the top turns the same way, slower and stronger. The sun gear drives three
// planets, which roll around inside a ring that stands still and take the carrier with them.
struct PlanetaryGearbox: Assembly {

    let room = 1  // between what turns and the case
    let steel: Color = "#c9ccd1"

    var ratio: Int = 4  // 3, 4, 5 Turns in for one out
    var module = 1      // 1, 1.25, 1.5 Tooth size (module)
    var width = 10      // 8...16 Gear width
    var play = 0.1      // 0.05...0.3 Play between teeth
    var turn = 0        // 0...360 Turn the input

    var body: some Assembly {
        let gears = GearSet(ratio: ratio, module: module, width: width, play: play)
        let base = Base(gears: gears), plate = CarrierPlate(gears: gears)
        let carrier = Carrier(gears: gears), lid = Lid(gears: gears)

        // from the bottom up
        let plateAt = base.thickness + room
        let gearsAt = plateAt + plate.thickness + gears.gap
        let carrierAt = gearsAt + width + gears.gap
        let lidAt = carrierAt + carrier.thickness + room
        let out = turn / ratio  // how far the carrier is

        // what turns
        Sun(gears: gears, boss: gearsAt - base.thickness, bearing: base.bearing)
            .rotated(gears.sunAngle(turn))
            .offset(z: gearsAt)
        for (i, place) in gears.places.enumerated() {
            Planet(gears: gears)
                .rotated(gears.planetAngle(place + out))
                .offset(x: gears.axis, z: gearsAt)
                .rotated(place + out)
                .part("planet \(i + 1)")
        }
        plate.rotated(out).offset(z: plateAt)
        carrier.rotated(out).offset(z: carrierAt)

        // what stands still
        base
        Ring(gears: gears, height: lidAt - base.thickness).offset(z: base.thickness)
        lid.offset(z: lidAt)

        // bought
        Bearing(base.bearing).offset(z: base.thickness - base.bearing.dimensions.width)
            .ghost("input bearing").color(steel)
        Bearing(gears.bearing).at(gears.axles).rotated(out)
            .offset(z: gearsAt + gears.bearingAt)
            .ghost("axle bearings").color(steel)
        Bearing(lid.bearing).offset(z: lidAt)
            .ghost("output bearing").color(steel)
        ButtonHeadScrew(gears.axle, length: ScrewLength.longest(upTo: carrierAt + carrier.thickness - plateAt - plate.head))
            .rotated(180, around: .x)
            .at(gears.axles).rotated(out)
            .offset(z: plateAt + plate.head)
            .ghost("axles").color(steel)
        SocketHeadScrew(Case.screw, length: ScrewLength.longest(upTo: lidAt + lid.thickness - lid.head))
            .at(Case(gears: gears).screws)
            .offset(z: lidAt + lid.thickness - lid.head)
            .ghost("case screws").color(steel)
    }
}
