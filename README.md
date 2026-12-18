# code2CAD

A live viewer for parametric CAD written in plain Swift with [OCCTSwift](https://github.com/SecondMouseAU/OCCTSwift) (OpenCascade). Your project doesn't depend on code2CAD: you open its folder, the way an editor opens a file.

- A slider for every size you mark, a draft in a few seconds, then the exact model
- The code next to the model: click a part to see its code, click a number to change it (⌘Z undoes), "Save to code" writes slider values into your Swift files
- Saving a Swift file rebuilds the model, with the first compile error shown on the page
- Pink marks on what a size changes, layers with transparency, a section cut, an exploded view, STL export
- Checks: each part is one valid, watertight solid, and the pairs you list don't overlap

macOS 13 or later, Swift 6.1.

## Install

With Homebrew:

```bash
brew tap s4cha/code2cad https://github.com/s4cha/code2CAD
brew install --HEAD code2cad
```

Or from a clone, without Homebrew:

```bash
git clone https://github.com/s4cha/code2CAD.git
cd code2CAD
make install
```

`make install` links `c2c` into `~/.local/bin` (`make install PREFIX=/usr/local` for another place) and keeps using the clone, so `git pull` and `make install` again to update, and keep the folder where it is. `make uninstall` removes the link.

Either way you get the `c2c` command. It needs Swift 6.1 or later (Xcode 16.3 or its command line tools), because it compiles the project you open.

## Use

```bash
c2c
```

opens your browser at http://localhost:8787. Inside a project it shows the project. Anywhere else it shows a page to choose one: a folder picker, your recent projects, or a path to paste. Any folder or file inside a project works. The first time a project is opened takes a minute or two, to compile OpenCascade.

- `c2c [view] [project] [port] [--no-open]`: the viewer, for the current folder by default
- `c2c build [project] [folder] [--params file] [--draft]`: writes the STL and STEP files to `project/out` and runs the checks, without the viewer

Try it on the example: `c2c Examples/box`. Without installing, run `swift run c2c Examples/box` in this folder.

## What your project needs

A Swift package that depends on OCCTSwift, with:

**A model type**, `Model` by default, holding every size, with a `build(draft:)` that returns the parts:

```swift
struct Model {
    var body = Body()
}

struct Assembly {
    var parts: [(name: String, shape: Shape)] = []  // made, exported and checked
    var references: [(name: String, shape: Shape)] = []  // bought, only shown
    var clashes: [(name: String, a: Shape, b: Shape)] = []  // must not overlap
    var notes: [String] = []
    var info: [String] = []
}

extension Model {
    // a draft is for the quick preview, leave slow details out
    func build(draft: Bool) throws -> Assembly {
        var a = Assembly()
        a.parts.append(("body", try body.shape()))
        return a
    }
}
```

**A comment above each size the viewer can change.** The struct must be reachable from the model through `var name = Type()`:

```swift
struct Body {
    // code2cad: 10...100 Body: Width
    var width: Double = 40
    // code2cad: toggle Body: Rounded corners
    var rounded: Double = 1
}
```

That's `// code2cad: <min>...<max> <Group>: <Label>`, or `toggle` instead of a range for a 0 or 1 checkbox. Without `Group:`, the struct name is the group.

**Optionally a `code2cad.json`** next to `Package.swift`, for what isn't geometry:

```json
{
  "title": "My thing",
  "model": "Model",
  "groups": ["Body", "Lid"],
  "anchors": { "z": ["body.height"] },
  "views": [{ "label": "Front", "from": [0, -1, 0.001] }],
  "layers": [
    { "label": "Body", "color": "#5b8ec4", "code": ["Body.swift", "struct Body"], "parts": ["body"] },
    { "label": "Screws", "color": "#8d939e", "printed": false, "visible": false, "parts": ["screw_*"] }
  ],
  "parts": [{ "match": "lid", "explode": [0, 0, 30], "color": "#e8994a" }]
}
```

`groups` orders the sliders, `anchors` lists, per axis, model properties that are positions, so the pink marks can tell a part that only moved along with one from a part that changed shape, `parts` sets the exploded-view offset and colour of matching parts (`*` matches anything, the first match wins).

`Examples/box/Sources/box/Geometry.swift` has helpers worth copying. OpenCascade can report success after a cut or join that did nothing, so its `cut` and `join` check the volume, `round` and `fillet` fall back to smaller radii, and `tube` sweeps a round wire along points.

## How it works

`c2c` writes a small package in your project's `.build/code2cad-harness`. It compiles your files (except `main.swift`) together with a generated runner that reads the marked sizes, so your types don't need to be `public` and your package never imports code2CAD.

## Licence

MIT. The viewer includes a copy of three.js (MIT, see `Sources/Code2CAD/viewer/vendor/LICENSE`). OCCTSwift and OpenCascade are LGPL 2.1 with an exception, see their repositories.
