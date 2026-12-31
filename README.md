<div align="center">

<img src="docs/icon.svg" width="112" alt="letCAD icon">

# letCAD Studio

**Simple, code-first CAD, ready for AI.**

Drag the model or type the code, and each follows the other.<br>
The live viewer and Mac app for [letCAD](https://github.com/letCAD/letCAD).

**[Try it in your browser](https://letcad-playground.vercel.app)**, with nothing to install

[![CI](https://github.com/letCAD/Studio/actions/workflows/ci.yml/badge.svg)](https://github.com/letCAD/Studio/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1c1d22?logo=apple&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-x86__64%20%7C%20arm64-1c1d22?logo=linux&logoColor=white)
![Export STEP, STL and 3MF](https://img.shields.io/badge/export-STEP%20%7C%20STL%20%7C%203MF-f2b400)
[![MIT](https://img.shields.io/badge/licence-MIT-4c9a5b)](LICENSE)

<p><img src="docs/two-way.gif" width="900" alt="A pen cup in letCAD Studio: pulling its height on the model or dragging its twist slider changes the number in the Swift code on the right, and typing a number in the code changes the model and the slider"></p>

Each of these is Swift code, and an example to open in Studio. Click one to see its code.

<a href="Examples/robot-gripper"><img src="Sources/StudioServer/viewer/examples/robot-gripper.png" width="134" alt="Robot gripper"></a>
<a href="Examples/planetary-gearbox"><img src="Sources/StudioServer/viewer/examples/planetary-gearbox.png" width="134" alt="Planetary gearbox"></a>
<a href="Examples/drone-frame"><img src="Sources/StudioServer/viewer/examples/drone-frame.png" width="134" alt="Drone frame"></a>
<a href="Examples/gear"><img src="Sources/StudioServer/viewer/examples/gear.png" width="134" alt="Gear"></a>
<a href="Examples/controller"><img src="Sources/StudioServer/viewer/examples/controller.png" width="134" alt="Controller"></a>
<a href="Examples/bearing-block"><img src="Sources/StudioServer/viewer/examples/bearing-block.png" width="134" alt="Bearing block"></a>
<a href="Examples/surf-fin"><img src="Sources/StudioServer/viewer/examples/surf-fin.png" width="114" alt="Surf fin"></a>
<a href="Examples/gridfinity-bin"><img src="Sources/StudioServer/viewer/examples/gridfinity-bin.png" width="114" alt="Gridfinity bin"></a>
<a href="Examples/air-duct-adapter"><img src="Sources/StudioServer/viewer/examples/air-duct-adapter.png" width="114" alt="Air duct adapter"></a>
<a href="Examples/pen-cup"><img src="Sources/StudioServer/viewer/examples/pen-cup.png" width="114" alt="Pen cup"></a>
<a href="Examples/parts-library"><img src="Sources/StudioServer/viewer/examples/parts-library.png" width="114" alt="Parts library"></a>
<a href="Examples/wrench"><img src="Sources/StudioServer/viewer/examples/wrench.png" width="114" alt="Wrench"></a>
<a href="Examples/toy-brick"><img src="Sources/StudioServer/viewer/examples/toy-brick.png" width="114" alt="Toy brick"></a>
<a href="Examples/phone-stand"><img src="Sources/StudioServer/viewer/examples/phone-stand.png" width="114" alt="Phone stand"></a>
<a href="Examples/syringe-holders"><img src="Sources/StudioServer/viewer/examples/syringe-holders.png" width="114" alt="Syringe holders"></a>
<a href="Examples/battery-case"><img src="Sources/StudioServer/viewer/examples/battery-case.png" width="114" alt="Battery case"></a>
<a href="Examples/pipe-clip"><img src="Sources/StudioServer/viewer/examples/pipe-clip.png" width="114" alt="Pipe clip"></a>
<a href="Examples/screw-mount"><img src="Sources/StudioServer/viewer/examples/screw-mount.png" width="114" alt="Screw mount"></a>
<a href="Examples/key-cover"><img src="Sources/StudioServer/viewer/examples/key-cover.png" width="114" alt="Key cover"></a>
<a href="Examples/bottle"><img src="Sources/StudioServer/viewer/examples/bottle.png" width="114" alt="Bottle"></a>
<a href="Examples/link-arm"><img src="Sources/StudioServer/viewer/examples/link-arm.png" width="114" alt="Link arm"></a>
<a href="Examples/gusset"><img src="Sources/StudioServer/viewer/examples/gusset.png" width="114" alt="Gusset"></a>
<a href="Examples/box"><img src="Sources/StudioServer/viewer/examples/box.png" width="114" alt="Box"></a>
<a href="Examples/cover"><img src="Sources/StudioServer/viewer/examples/cover.png" width="114" alt="Cover"></a>
<a href="Examples/cube-in-box"><img src="Sources/StudioServer/viewer/examples/cube-in-box.png" width="114" alt="Cube in box"></a>
<a href="Examples/cam-cover"><img src="Sources/StudioServer/viewer/examples/cam-cover.png" width="114" alt="Cam cover"></a>
<a href="Examples/plug"><img src="Sources/StudioServer/viewer/examples/plug.png" width="114" alt="Plug"></a>
<a href="Examples/cube"><img src="Sources/StudioServer/viewer/examples/cube.png" width="114" alt="Cube"></a>

</div>

A comment turns a size into a slider:

```swift
struct Cover: Solid {
    var hole = 12     // 12, 15, 20, 25 Hole diameter
    var height = 2.1  // 0.8...3

    var body: some Solid {
        Cylinder(d: hole + 7, h: height)
            .fillet(0.6, edges: .top)
            .adding { Cylinder(d: hole - 0.2, h: 4).offset(z: -4) }
    }
}
```

A `var` that is `true` or `false` is a switch, without a comment, and one that holds an `enum` of yours is a choice between its cases, by name.

That file is a whole model. Several parts go together in an `Assembly`, written the same way:

```swift
struct CubeInBox: Assembly {
    var body: some Assembly {
        Container {
            Cube()
        }
    }
}
```

- **Code and sliders, both ways.** Let go of a slider and the new number is in your Swift file. Change the number in the code and the slider and the model follow.
- **Instant preview.** The model follows while you drag or type, then the exact solid replaces it.
- **Click a part, see its code.**
- **Click an edge, get the rule.** ⌥-click writes the `edges:` that a rounding or chamfer needs.
- **Checked every time.** Watertight solids, clashes, clearances, and your own requirements such as the thinnest wall.
- **See how far it bends.** Press or pinch a part in the browser viewer and see how much it gives, with the parts that hold it up, using Gmsh and CalculiX. See [Tests](docs/Guide.md#tests).
- **Ready to print.** 3MF, STL and STEP for each part, one 3MF plate with all of them named and coloured for your slicer, and one STEP assembly for other CAD apps.
- **Not locked in.** Your model is a plain Swift package in git. `letcad build` exports and checks it in CI too.

## Ask for a part in words

Say what you need, and an AI model of your choice writes the letCAD code with your own API key. You read the code and see the part before either is in your project, and then it's yours to change. See [Ask](docs/Guide.md#ask).

<p align="center"><img src="docs/ask.gif" width="900" alt="letCAD Studio: 'A wall hook for my headphones' is typed, its Swift code appears line by line, the hook is previewed in 3D, taken into the project, and made longer with a slider"><br><sub>Recorded with an answer Claude wrote beforehand; the waits are shortened.</sub></p>

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/letCAD/Studio/main/install.sh | sh
```

This downloads Studio and its examples to `~/letCAD-Studio`, builds the `letcad` command there and links it into `~/.local/bin`, and puts the letCAD Studio app in the Applications folder of your home folder, or among your applications on Linux. The first build takes a few minutes. [The script](install.sh) doesn't use sudo; run it again to update.

- **Mac**: it needs Apple silicon (M1 or later) and Xcode 26, or its command line tools, which the script asks to install on a Mac without them.
- **Linux**: it needs [Swift 6.3](https://www.swift.org/install/linux/) or later, on Ubuntu 22.04, Debian 12 or newer. Everything but the Mac app is there, in your browser.

Keep the folder: the command and the app run from it. `make app` in it also builds a native Mac app, which shows the model without the browser, in `.build/letCAD Studio.app`. For other ways to install, see the [guide](docs/Guide.md#install).

On a Mac you can also install it with [Homebrew](https://brew.sh):

```bash
brew tap letcad/studio https://github.com/letCAD/Studio
brew install letcad/studio/letcad
```

It builds the `letcad` command and the app of the last release, and prints how to put the app in your Applications folder. `brew upgrade` updates it.

## Try it

To look around first, open an example in the [playground](https://letcad-playground.vercel.app). It runs Studio on a machine of your own for 10 minutes, and doesn't keep your changes.

Once it's installed, open **letCAD Studio**, or run `letcad` in a new terminal window, and choose an example or press New. An example opens as a copy, saved with your new projects in `~/letCAD-Projects`.

The first time may take some seconds, while it compiles. `cube` is the smallest model to start from, `cube-in-box` the smallest with two parts, `bottle` shows most of what letCAD can do.

## Learn more

- [Guide](docs/Guide.md): the viewer, the Mac app, what a project needs, clearances, requirements and `code2cad.json`
- [letCAD reference](https://github.com/letCAD/letCAD/blob/main/docs/Reference.md): shapes, modifiers and standard parts
- [letCAD tutorials](https://swiftpackageindex.com/letcad/letcad/0.5.0/tutorials/letcadtutorials): learn letCAD step by step
- [letCAD documentation](https://swiftpackageindex.com/letCAD/letCAD/0.5.0/documentation/letcad): every type and function, on the Swift Package Index

## Stack

Your model is written with [letCAD](https://github.com/letCAD/letCAD), then goes two ways: through letCAD's Kernel and Open CASCADE for the exact solid, its checks and its exports, and as distance functions drawn on the GPU for the [instant preview](docs/Guide.md#instant-preview). Studio shows the preview at once and the exact solid when it is ready, in the browser or the Mac app. What runs when you change something, and what runs at the same time, is drawn in the [guide](docs/Guide.md#how-it-works).

## Credits

letCAD Studio stands on open-source projects:

- **Open CASCADE Technology**, the geometry kernel: [website](https://occt3d.com), [repository](https://github.com/Open-Cascade-SAS/OCCT).
- **OCCTSwift** by SecondMouseAU, which brought it to Swift and which letCAD and Studio were first built on: [website](https://secondmouseau.github.io/OCCTSwift/), [repository](https://github.com/SecondMouseAU/OCCTSwift).
- **three.js**, which draws the model in the browser: [website](https://threejs.org), [repository](https://github.com/mrdoob/three.js).
- **SwiftSyntax** by the Swift project, which changes your code safely: [repository](https://github.com/swiftlang/swift-syntax).
- **Gmsh** by Christophe Geuzaine and Jean-François Remacle, and **CalculiX** by Guido Dhondt and Klaus Wittig, which work out how far a part bends: [Gmsh](https://gmsh.info), [CalculiX](https://www.calculix.de).
- **Inigo Quilez**, whose [distance functions](https://iquilezles.org/articles/distfunctions) help draw the instant preview.

### Cadova came first

After starting letCAD, I discovered [Cadova](https://github.com/tomasf/Cadova) by Tomas Franzén, which was already doing CAD in Swift, in the style of SwiftUI. Credit to them for being there first. They built something really cool, so go check it out.

The main differences:

- **Exact solids.** Cadova builds watertight meshes with [Manifold](https://github.com/elalish/manifold), ready to print as 3MF or STL. letCAD builds exact solids with Open CASCADE: a cylinder stays a true cylinder, and STEP takes it to other CAD apps.
- **Both ways.** Cadova's viewers follow your code. In Studio you can also drag the model, and the code follows.

## Licence

Studio is MIT. It includes three.js ([MIT](Sources/StudioServer/viewer/vendor/LICENSE)) and formulas by Inigo Quilez ([MIT](Sources/StudioServer/viewer/vendor/LICENSE-distance-functions)). Open CASCADE is LGPL 2.1 with an exception, and SwiftSyntax is Apache 2.0. Gmsh and CalculiX are GPL 2 or later: they aren't included, and Studio runs them as separate programs if you install them.
