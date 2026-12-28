<div align="center">

<img src="docs/icon.svg" width="112" alt="letCAD icon">

# letCAD Studio

**Write parts in Swift, drag sliders, watch the solid change.** The live viewer and Mac app for [letCAD](https://github.com/letCAD/letCAD).

[![CI](https://github.com/letCAD/Studio/actions/workflows/ci.yml/badge.svg)](https://github.com/letCAD/Studio/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1c1d22?logo=apple&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-x86__64%20%7C%20arm64-1c1d22?logo=linux&logoColor=white)
![Export STEP, STL and 3MF](https://img.shields.io/badge/export-STEP%20%7C%20STL%20%7C%203MF-f2b400)
[![MIT](https://img.shields.io/badge/licence-MIT-4c9a5b)](LICENSE)

<img src="docs/screenshot.png" width="900" alt="A screw-top bottle in letCAD Studio: sliders on the left, the model in the middle, its Swift code on the right">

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

A `var` that is `true` or `false` is a switch, without a comment.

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
- **Ask for a part in words.** An AI model of your choice writes the letCAD code with your own API key, and you see it before it runs. See [Ask](docs/Guide.md#ask).
- **Ready to print.** 3MF, STL and STEP for each part, one 3MF plate with all of them named and coloured for your slicer, and one STEP assembly for other CAD apps.
- **Not locked in.** Your model is a plain Swift package in git. `letcad build` exports and checks it in CI too.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/letCAD/Studio/main/install.sh | sh
```

This downloads Studio and its examples to `~/letCAD-Studio`, builds the `letcad` command there and links it into `~/.local/bin`, and puts the letCAD Studio app in the Applications folder of your home folder, or among your applications on Linux. The first build takes a few minutes. [The script](install.sh) doesn't use sudo; run it again to update.

- **Mac**: it needs Xcode 26, or its command line tools, which the script asks to install on a Mac without them.
- **Linux**: it needs [Swift 6.3](https://www.swift.org/install/linux/) or later, on Ubuntu 22.04, Debian 12 or newer. Everything but the Mac app is there, in your browser.

Keep the folder: the command and the app run from it. `make app` in it also builds a native Mac app, which shows the model without the browser, in `.build/code2CAD.app`. For other ways to install, see the [guide](docs/Guide.md#install).

On a Mac you can also install it with [Homebrew](https://brew.sh):

```bash
brew tap letcad/studio https://github.com/letCAD/Studio
brew install --HEAD letcad/studio/letcad
```

It builds the same `letcad` command and app, and prints how to put the app in your Applications folder. To update, run `brew upgrade --fetch-HEAD letcad`.

## Try it

Open **letCAD Studio**, or run `letcad` in a new terminal window, and choose an example or press New. An example opens as a copy, saved with your new projects in `~/letCAD-Projects`.

The first time may take some seconds, while it compiles. `cube` is the smallest model to start from, `cube-in-box` the smallest with two parts, `bottle` shows most of what letCAD can do.

## Learn more

- [Guide](docs/Guide.md): the viewer, the Mac app, what a project needs, clearances, requirements and `code2cad.json`
- [letCAD reference](https://github.com/letCAD/letCAD/blob/main/docs/Reference.md): shapes, modifiers and standard parts

## Stack

<a href="docs/stack.html"><img src="docs/stack.png" width="360" alt="The letCAD Studio stack: your Swift model, letCAD, then OCCTSwift and OpenCascade for the exact solid beside distance functions raymarched on the GPU for the instant preview, then Studio, drawn by three.js in the browser and SceneKit in the Mac app"></a>

Your model is written with [letCAD](https://github.com/letCAD/letCAD), then goes two ways: through OCCTSwift and Open CASCADE for the exact solid, its checks and its exports, and as distance functions drawn on the GPU for the [instant preview](docs/Guide.md#instant-preview). Studio shows the preview at once and the exact solid when it is ready, in the browser or the Mac app. What runs when you change something, and what runs at the same time, is drawn in the [guide](docs/Guide.md#how-it-works).

## Credits

letCAD Studio stands on open-source projects:

- **Open CASCADE Technology**, the geometry kernel: [website](https://occt3d.com), [repository](https://github.com/Open-Cascade-SAS/OCCT).
- **OCCTSwift** by SecondMouseAU, which brings it to Swift: [website](https://secondmouseau.github.io/OCCTSwift/), [repository](https://github.com/SecondMouseAU/OCCTSwift). Studio uses a [frozen copy](https://github.com/letCAD/OCCTSwift) of it.
- **three.js**, which draws the model in the browser: [website](https://threejs.org), [repository](https://github.com/mrdoob/three.js).
- **SwiftSyntax** by the Swift project, which changes your code safely: [repository](https://github.com/swiftlang/swift-syntax).
- **Gmsh** by Christophe Geuzaine and Jean-François Remacle, and **CalculiX** by Guido Dhondt and Klaus Wittig, which work out how far a part bends: [Gmsh](https://gmsh.info), [CalculiX](https://www.calculix.de).
- **Inigo Quilez**, whose [distance functions](https://iquilezles.org/articles/distfunctions) help draw the instant preview.

## Licence

Studio is MIT. It includes three.js ([MIT](Sources/Code2CAD/viewer/vendor/LICENSE)) and formulas by Inigo Quilez ([MIT](Sources/Code2CAD/viewer/vendor/LICENSE-distance-functions)). OCCTSwift and Open CASCADE are LGPL 2.1 with an exception, and SwiftSyntax is Apache 2.0. Gmsh and CalculiX are GPL 2 or later: they aren't included, and Studio runs them as separate programs if you install them.
