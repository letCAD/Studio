import LetCADParts

// A small electronics box bolted to a 2020 rail. The holes, posts and hardware all follow the screw size chosen.
struct ControllerBox: Assembly {

    var screws = Screws()

    var housing: Housing { Housing(screws: screws) }
    var lid: Lid {
        Lid(width: housing.outerWidth, depth: housing.outerDepth, screw: screws.thread, holes: housing.posts)
    }

    var body: some Assembly {
        let top = housing.top, rail = housing.outerWidth + 40

        housing
        lid.offset(z: top)

        // bought
        ButtonHeadScrew(screws.thread, length: screws.length(lid: lid.thickness))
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
}
