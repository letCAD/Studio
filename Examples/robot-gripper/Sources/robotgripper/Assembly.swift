import Foundation
import Parts

// One small servo closes both fingers. It turns the left arm, whose teeth turn the right one the other way. A second arm
// beside each makes a parallelogram, so the fingers stay parallel at any opening.
struct RobotGripper: Assembly {

    let steel: Color = "#c9ccd1"

    var opening = 24     // 0...50 Between the pads
    var reach = 45       // 35...60 Arm length
    var jawLength = 32   // 25...50
    var jawHeight = 20   // 14...30
    var play = 0.1       // 0.05...0.3 Play between teeth
    var holdsBar = true

    var linkage: Linkage { Linkage(reach: reach, opening: opening) }

    var body: some Assembly {
        let links = linkage, servo = Servo()
        let base = Base(links: links, servo: servo), cover = Cover(links: links)
        let finger = Finger(links: links, length: jawLength, height: jawHeight)
        let pad = finger.pad

        // from the bottom up
        let armsAt = base.armsAt
        let coverAt = armsAt + links.thickness + links.gap
        let coverTop = coverAt + cover.thickness

        // what moves, drawn on the right and mirrored for the left
        for side in ["left", "right"] {
            let isLeft = side == "left"
            let tip = links.gear + links.swing

            mirrored(isLeft) { GearArm(links: links, play: play, horn: isLeft ? servo.horn : nil).rotated(links.angle).offset(x: links.gear.x, z: armsAt) }
                .part("\(side) gear arm")
            mirrored(isLeft) { SideArm(links: links).rotated(links.angle).offset(x: links.side.x, y: links.side.y, z: armsAt) }
                .part("\(side) side arm")
            mirrored(isLeft) { finger.offset(x: tip.x, y: tip.y, z: coverAt) }
                .part("\(side) finger")
            mirrored(isLeft) { pad.offset(x: tip.x, y: tip.y, z: coverAt) }
                .part("\(side) pad")
        }

        // what stands still
        base
        cover.offset(z: coverAt)
        Wrist(plate: base).offset(y: base.back)

        // bought
        servo.offset(x: -links.gear.x).ghost().color("#2f6fb5")
        servo.horn.rotated(-links.angle).offset(x: -links.gear.x, z: servo.hornAt).ghost("servo horn").color("#f4f4f2")
        SocketHeadScrew(.m2, length: 6)
            .rotated(180, around: .x)
            .at(servo.screws)
            .offset(x: -links.gear.x, z: -servo.tab)
            .ghost("servo screws").color(steel)

        Bearing(Linkage.bearing).at(links.bearings).offset(z: armsAt + links.shoulder)
            .ghost("bearings").color(steel)
        ButtonHeadScrew(.m3, length: 10)  // through the bearings, into the fingers
            .rotated(180, around: .x)
            .at(links.fingerPivots)
            .offset(z: armsAt + links.shoulder)
            .ghost("finger screws").color(steel)
        ButtonHeadScrew(.m3, length: ScrewLength.longest(upTo: coverTop))  // through the bearings, into the base
            .at(links.fixedPivots)
            .offset(z: coverTop)
            .ghost("pivot screws").color(steel)
        ButtonHeadScrew(.m3, length: 12)
            .at(links.columns)
            .offset(z: coverTop)
            .ghost("cover screws").color(steel)

        HeatSetInsert(.m4).at(base.wristScrews)
            .ghost("inserts").color("#c9a24b")
        ButtonHeadScrew(.m4, length: 12).at(base.wristScrews)
            .offset(z: base.thickness)
            .ghost("wrist screws").color(steel)

        if holdsBar {
            Cylinder(d: pad.holds(opening), h: jawHeight + 40)
                .offset(y: links.swing.y + finger.middle, z: coverAt + finger.thickness - jawHeight - 20)
                .ghost("bar").color("#d8b98a")
        }
    }

    // An MG90S gives about 0.18 Nm at 4.8 V, and the arms turn that into a push on both fingers.
    var info: [String] {
        let push = 180 / (2 * -linkage.swing.y)
        return [
            String(format: "The servo is %.0f° from closed, and squeezes with %.1f N at most", linkage.angle - linkage.closed, push),
            String(format: "It holds a bar up to %.1f mm thick like this", Pad.holds(opening)),
        ]
    }

    func mirrored(_ left: Bool, @SolidBuilder _ solid: () -> Group) -> Modified {
        left ? solid().mirrored(.x) : solid().offset()
    }
}
