<div align="center">

<img src="docs/icon.svg" width="112" alt="letCAD icon">

# letCAD Studio

**Write parts in Swift, drag sliders, watch the solid change.** The live viewer and Mac app for [letCAD](https://github.com/letCAD/letCAD).

[![CI](https://github.com/letCAD/Studio/actions/workflows/ci.yml/badge.svg)](https://github.com/letCAD/Studio/actions/workflows/ci.yml)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1c1d22?logo=apple&logoColor=white)
![Export STEP and STL](https://img.shields.io/badge/export-STEP%20%7C%20STL-f2b400)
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
            .rounded(0.6, edges: .top)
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
- **Ready to print.** STL and STEP for each part, and one STEP assembly for other CAD apps.
- **Not locked in.** Your model is a plain Swift package in git. `c2c build` exports and checks it in CI too.

## Install

It needs Xcode 26, or its command line tools.

```bash
git clone https://github.com/letCAD/Studio.git
cd Studio
make install    # the c2c command
make app        # the Mac app, in .build/code2CAD.app
```

Keep the folder: both run from it. There is a Homebrew formula too, see the [guide](docs/Guide.md#install).

## Try it

```bash
c2c Examples/bottle
```

The first time takes a minute or two, while it compiles. `Examples/cube` is the smallest model to start from, `Examples/cube-in-box` the smallest with two parts, and the Mac app's ⌘N copies any example as a new project.

## Learn more

- [Guide](docs/Guide.md): the viewer, the Mac app, what a project needs, clearances, requirements and `code2cad.json`
- [letCAD reference](https://github.com/letCAD/letCAD/blob/main/docs/Reference.md): shapes, modifiers and standard parts

## Licence

MIT. The viewer includes three.js (MIT, see its [licence](Sources/Code2CAD/viewer/vendor/LICENSE)). OCCTSwift and OpenCascade are LGPL 2.1 with an exception.
