import LetCADParts

// A small electronics box bolted to a 2020 rail. The holes, posts and hardware all follow the screw size chosen.
struct ControllerBox: Assembly {

    var screws = Screws()

    var housing: Housing { Housing(screws: screws) }
    var lid: Lid { Lid(housing: housing) }
    var screwLength: Double { screws.length(lid: lid.thickness) }

    var body: some Assembly {
        let top = housing.top, rail = housing.outerWidth + 40

        housing
        lid.offset(z: top)

        // bought
        ButtonHeadScrew(screws.thread, length: screwLength)
            .at(housing.posts).offset(z: top + lid.thickness - screws.head.height)
            .ghost("screws")
        screws.insert
            .at(housing.posts).offset(z: top)
            .ghost("inserts")
        ButtonHeadScrew(Extrusion.bolt, length: 8)
            .at(housing.mountHoles).offset(z: housing.wall)
            .ghost("mount screws")
        Extrusion(.p2020, length: rail)
            .rotated(90, around: .y).offset(x: -rail / 2, z: -Extrusion.grid / 2)
            .ghost("rail")
    }

    var info: [String] {
        ["Lid: 4 x \(screws.thread) x \(Int(screwLength)) button head (ISO 7380) into \(screws.thread) heat-set inserts",
         "Rail: 2 x \(Extrusion.bolt) x 8 button head with T-nuts"]
    }
}
