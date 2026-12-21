# code2CAD

A live viewer for parametric CAD written in plain Swift with [OCCTSwift](https://github.com/SecondMouseAU/OCCTSwift) (OpenCascade). Your project doesn't depend on code2CAD: you open its folder, the way an editor opens a file.

## Why code2CAD

**Your model is plain Swift.** It lives in git like the rest of your code: readable diffs, branches, pull requests, code review, and tests in CI that catch a part that broke. Share parts as Swift packages.

**Parameters are code, and they still get sliders.** Mark a property with a comment and it becomes a live slider. Behind it you have real logic: `if`, `for`, computed sizes, types. A whole family of parts is one struct.

```swift
struct Cover: Solid {
    // code2cad: 12, 15, 20, 25 Cover: Hole diameter
    var hole: Double = 12
    // code2cad: 0.8...3 Cover: Height
    var height: Double = 2.1

    var body: some Solid {
        Cylinder(d: hole + 7, h: height)
            .rounded(0.6, edges: .top)
            .adding { Cylinder(d: hole - 0.2, h: 4).offset(z: -4) }
    }
}

@Test func everySizeBuilds() {
    for hole in [12.0, 15, 20, 25] {
        #expect(Cover(hole: hole).volume > 0)
    }
}
```

**Local, free, yours.** It runs on your Mac, opens any folder, and your project never depends on it. `c2c build` writes STL and STEP files from a script, so exports can run in CI too.

**Made for working with AI.** A model is text, so an AI assistant can read it, change it, build it and run its tests, the same way it works on any other code. Shapes makes that work cheaper and more reliable:

- **Fewer tokens.** The box with a lid from `Examples/box` takes 30 lines and about 1,440 characters written with OCCTSwift alone, and 23 lines and 700 characters in Shapes: half the size, and every line says what it means instead of spelling out corner coordinates. Shorter code is cheaper to read and edit, and more of a model fits in the assistant's context. [`SameBoxTests`](Tests/ShapesTests/SameBoxTests.swift) builds both and checks they give the same solids.
- **Intent you can read.** Shapes is declarative: the code says what the part is, a box with rounded vertical edges and a plug stacked under the lid. Plain OCCTSwift is imperative: make this box at these coordinates, filter edges by position, fillet them, cut. An assistant, or a reviewer, sees what a change means without replaying the steps.
- **Less geometry in its head.** Assistants are weak at mental geometry: corner coordinates, tangent points, which edge is the top one. With Shapes the code states the intent, `Stack(.down)`, `.rounded(3, edges: .vertical)`, `.cut(on: .front)`, and the library works out where things are.
- **It can check its own work.** Volume tests, `gap` and `clashes`, and the watertight-solid checks of `c2c build` let an assistant prove a change did what it meant, and CI catches it when it didn't.
- **A language it knows.** Swift and SwiftUI-style builders are all over the code it learned from, so it writes them fluently.

## What you get

- A slider for every size you mark, a draft in a few seconds, then the exact model
- Colours marked in the code too, changed with a colour picker without a rebuild
- Click an edge or a face to get its rule: with the caret in a `.rounded` or `.chamfered`, ⌥-click the model and the call gets the shortest rule that takes those edges, such as `.of("hole").at(.top)`, written by what the edges are so it still takes them when the sizes change
- The code next to the model: click a part to see its code, click a number to change it. Moving a slider writes its value into your Swift file when you let go, so git shows the file as changed (⌘Z undoes)
- Saving a Swift file rebuilds the model, with the first compile error shown on the page
- Pink marks on what a size changes, layers with transparency, a section cut, an exploded view, STL export
- Checks: each part is one valid, watertight solid, and the pairs you list don't overlap
- Requirements written in the code, such as a thinnest wall or the room around a battery, listed above the sliders with ✓ or ✗ after each exact build, and ✗ fails `c2c build` and CI

macOS 13 or later, Swift 6.2.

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

Either way you get the `c2c` command. It needs Swift 6.2 or later (Xcode 26 or its command line tools), because it compiles the project you open.

## Use

```bash
c2c
```

opens your browser at http://localhost:8787. Inside a project it shows the project. Anywhere else it shows a page to choose one: a folder picker, your recent projects, or a path to paste. Any folder or file inside a project works. If another model is already shown on that port, it uses the next free one; the same model just opens again. The first time a project is opened takes a minute or two, to compile OpenCascade.

- `c2c [view] [project] [port] [--no-open]`: the viewer, for the current folder by default
- `c2c build [project] [folder] [--params file] [--draft]`: writes the STL files to `project/out/stl` and the STEP files to `project/out/step` and runs the checks, without the viewer. Bought parts go in a `reference/` folder in each, and a draft writes no STEP. It also writes `project/out/assembly.step`, the whole model for a CAD app: one assembly named after the model's `title`, every part an instance named after it and in the colour the viewer paints it (a colour marked in the code, then `code2cad.json`'s for the part, then its layer's), and the bought parts in a `reference` sub-assembly. It is in millimetres, as AP214 like the part STEPs, since OCCTSwift doesn't write AP242 yet. A focused build, of only some parts, writes none

Try it on the examples: `c2c Examples/box` (written with OCCTSwift directly), or `c2c Examples/cube`, `Examples/lsh20`, `Examples/plug`, `Examples/cam-cover`, `Examples/pen-cup`, `Examples/wrench`, `Examples/phone-stand` and `Examples/bottle` for ones written with Shapes, and `Examples/controller` for one built on the Parts library (`plug` and `cam-cover` use its `Hole.drilled` for their panels). Without installing, run `swift run c2c Examples/box` in this folder.

### The Mac app

The same viewer as a native Mac app, in SwiftUI with the model drawn by SceneKit (Metal). The browser viewer keeps working as before, and both can show the same model at once.

```bash
make app            # builds .build/code2CAD.app, open it or drag it to Applications
swift run code2CADApp   # or straight from this folder
```

- Open a project with ⌘O, from Open Recent (shared with `c2c`'s start page), or by dropping its folder on a window. A folder that holds several models offers a list.
- File → New from Template (⌘N) copies one of the examples as a new project.
- Sizes as sliders, menus and switches on the left, with a draft while you drag and the exact model after, the requirements above them with ✓ or ✗, and advanced sizes folded away. Parts with their colours, to hide, show alone, or export one as STL or STEP.
- The model's code on the right, with Swift colours, ⌘S to save and rebuild, ⌘/ to comment, ⌘[ ⌘] to indent, and completion with Esc or ⌃Space.
- ⌘E exports every part as STL and STEP, and the whole model as `assembly.step`, with the checks (`c2c build` with the sizes shown), ⌘R rebuilds, ⌘0 fits the model, ⇧⌘B opens the same model in the browser, ⇧⌘X in Xcode.

Like `make install`, the app keeps using this folder: it runs this folder's `c2c` for each window, which compiles the model and builds it, and reads the same JSON as the browser page. It has what the browser page has beside the model: slider values written back into the code, the instant preview while a slider moves (raymarched in Metal), ⌥-click edge rules, a section cut, the Fit list with its clashes drawn on the model, and hovering a size's eye to see in pink what it changes, explode, isolating a layer or a part (changes then build only it), the layers with their eye, colour picker and opacity, the named views, the package's file tree, and clicking a part, a size or a requirement to see its code.

Its code editor completes as Xcode does, with SourceKit-LSP, the language server that comes with Xcode and its command line tools (`xcrun sourcekit-lsp`): the list opens as you type and after a dot, with what the model's package, Shapes and Swift offer at the caret; Return or Tab takes an entry, its arguments become `<#placeholders#>` that Tab goes through, and Esc or ⌃Space asks. The first answers wait for SourceKit-LSP to read the package; until then, or without it, the browser's word list answers.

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

**Optionally, focused builds.** In the viewer, isolate a part or layer and press **Build only this**: while you change sizes, only what's shown is built, and the checks are skipped until you show everything again. To make that faster, give `build` an `only:` and leave out what isn't asked for; without it the whole model is built and the rest dropped:

```swift
func build(draft: Bool, only: Set<String>? = nil) throws -> Assembly {
    var a = Assembly()
    if only?.contains("body") ?? true { a.parts.append(("body", try body.shape())) }
    if only == nil { /* clashes and measurements, which need every part */ }
    return a
}
```

**A comment above each size the viewer can change.** The struct must be reachable from the model through `var name = Type()`:

```swift
struct Body {
    // code2cad: 10...100 Body: Width
    var width: Double = 40
    // code2cad: toggle Body: Rounded corners
    var rounded: Double = 1
    // code2cad: 3, 4, 5, 6, 8 Body: Screw size
    var screw: Double = 4
}
```

That's `// code2cad: <min>...<max> <Group>: <Label>`, `toggle` instead of a range for a 0 or 1 checkbox, or a list of numbers separated by commas when only those values make sense, such as standard screw sizes or sheet thicknesses. A list shows as buttons side by side, or as a menu when it has more than six values, and `c2c build --params` refuses a value that isn't in it. Without `Group:`, the struct name is the group. Put `advanced` in front, `// code2cad: advanced 0...0.5 Case: Slip fit`, for a tuning size: it is folded away under **Advanced** at the end of its group until you open it. Only the properties marked like this become sliders.

**Optionally, requirements in the code**: what the design must meet rather than a size to try, such as a strap width, the thinnest wall you can print, or the room kept around a battery:

```swift
// code2cad: requirement Strap: Width
let strapWidth = 25.0
// code2cad: requirement wall(cup, cap) Print: Thinnest wall
let thinnestWall = 1.0
// code2cad: requirement gap(battery / cap) Battery: Room around the cell
let batteryRoom = 0.4
```

That's `// code2cad: requirement <Group>: <Label>`, followed by a `let` or `var` with a number, at the top level or in any struct. A plain one drives the geometry, like the strap width your code reads, and is only shown. `wall(parts)` checks that the parts are nowhere thinner, `wall` alone every printed part. `gap(a / b)` checks that the two are at least that far apart, a single name every pair it's in, several separated by commas, `*` matches anything. The viewer lists them in a **Requirements** panel above the sliders, read-only: changing one is done in the code, on purpose. After each exact build a checked one gets ✓ with the thinnest wall or the nearest gap found, or ✗ with where it fails, drawn on the model; click it to look there and to see its line in the code. A requirement not met is a problem, so `c2c build` exits with 1 and CI fails. Drafts and focused builds don't check them.

The wall is measured with rays sent straight into each part from points all over its surface, about half the wall apart: how far each goes before it comes out on the other side. A place counts only when it is thin over a few mm², so the tip of a sharp corner, such as where two strokes of an engraved letter meet, is left out. Long sharp edges still count, such as a knife edge, a thread's crest or a narrow ridge between engraved letters, so list the parts to check rather than every one when a part has those. In a model's own tests, `built.walls(of: "cup", thinnerThan: 1.2)` from Shapes gives the same answer.

**Optionally, colours in the code**, marked the same way:

```swift
struct Lid {
    // code2cad: color lid, lid_*
    var color = "#e8994a"
}
```

That's `// code2cad: color <parts>`, followed by a `var` or `let` with a `"#rrggbb"` string. It colours the parts named (`*` matches anything). Without part names, it colours the layer whose `code` in `code2cad.json` points at its struct. The colour is read from the text, so changing it repaints the model without compiling or building, and clicking a layer's swatch in the viewer opens a colour picker that saves to this line (⌘Z undoes). A part gets its colour in the code first, then its colour in `code2cad.json`, then its layer's colour in the code, then in `code2cad.json`. It has to be a literal, so it can't depend on a size.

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
  "parts": [{ "match": "lid", "explode": [0, 0, 30], "color": "#e8994a" }],
  "clearance": { "gap": 0.2, "touching": ["body / lid"], "pressed": ["clip / body"], "skip": ["screw_*"] }
}
```

`clearance` sets how parts are checked against each other, see below. `groups` orders the sliders, `anchors` lists, per axis, model properties that are positions, so the pink marks can tell a part that only moved along with one from a part that changed shape, `parts` sets the exploded-view offset and colour of matching parts (`*` matches anything, the first match wins).

### Clearance and clashes

Every exact build measures every pair of parts: each printed part against the others and against the bought ones. A pair that overlaps fails the build, `c2c build` exits with 1, so CI catches it. In the viewer the shared volume is drawn in red, through the parts in front, and parts nearer than the gap you keep (0.2 mm by default, set in the panel's **Fit** list) get orange dots on their nearest points, with a line between them. Click a line of the list to look at it. Drafts and focused builds aren't checked.

In `code2cad.json`, `clearance` takes:

- `gap`: the gap in mm to keep, the default for the panel's setting. Pairs up to the larger of it and 1 mm are measured, so the panel can go that high without building again.
- `strict`: `true` fails the build on a gap below `gap` too, or on parts that touch, not only on overlaps. Without it they are listed by `c2c build` as `close:` lines.
- `touching`: pairs meant to touch or sit close, such as a lid on its box, shown in grey. `"lid / body"` is that pair either way round, a single name every pair it's in, `*` matches anything.
- `pressed`: pairs meant to overlap a little, such as ribs that grip a hole or a barb that snaps under a rim. Their overlap is drawn and listed in grey, and doesn't fail the build.
- `skip`: pairs or parts never measured, such as a thread that is meant to bite.
- `references`: `true` also measures bought parts against each other.

The pairs in `Assembly.clashes` are still checked for overlap when they aren't already, such as two bought parts.

In a model's own tests, `built.fits(within: 0.2)` from Shapes gives the same list: `#expect(built.fits(within: 0.2).filter { $0.kind == .overlap }.isEmpty)`.

### Several models in one package

A package can hold several models that share code. Give each its own folder and target, with its own `code2cad.json`, and put what they share in a library target:

```swift
targets: [
    .target(name: "Shared", dependencies: [occt], path: "shared"),
    .executableTarget(name: "Lid", dependencies: ["Shared", occt], path: "lid", exclude: ["code2cad.json", "out"]),
    .executableTarget(name: "Base", dependencies: ["Shared", occt], path: "base", exclude: ["code2cad.json", "out"]),
]
```

`c2c` in `lid/` opens the lid, `c2c base` from the package opens the base. `c2c` in the package, or in any folder above it, opens the model used last there. The viewer's sidebar starts with a file tree of the package: a model's own file opens in the code pane, any other code file (a shared library, `Package.swift`) opens read-only, and a file or folder of another model switches to that model in the same tab. The folder with the `code2cad.json` is the model's: its `out/` and the paths its code reads are there. All the models compile in one generated package, so OpenCascade compiles once, and two can be open at once on different ports. What the library exports must be `public`. The viewer only watches the model's own folder, so after changing a library, save one of the model's files to recompile.

`Examples/box/Sources/box/Geometry.swift` has helpers worth copying. OpenCascade can report success after a cut or join that did nothing, so its `cut` and `join` check the volume, `round` and `fillet` fall back to smaller radii, and `tube` sweeps a round wire along points.

## Shapes: the model written like SwiftUI

The package also has `Shapes`, a small declarative layer over OCCTSwift, in its own library so it can move to its own repository later. It uses OCCTSwift only, never code2CAD. Solids are structs with a `body`, and they stack the way views do:

```swift
import Shapes

struct Battery: Solid {
    var body: some Solid {
        Stack(.up) {
            Cylinder(d: 33.3, h: 59.4)
            Cylinder(d: 8, h: 2.1)  // starts where the first one ends
        }
    }
}

Box(60, 40, 25)
    .rounded(3, edges: .vertical)
    .hollow(wall: 2, open: .top)
    .cut(on: .front, from: .bottom) {
        Slot(9, 3.5).at(y: 6)  // a USB-C port, through the front wall only
    }
```

- **Building blocks** `Box`, `Cylinder`, `Cone` and `Sphere` are centred on the Z axis and stand on z = 0 (the sphere is centred on the origin). `d:` gives a diameter and `r:` a radius, like `Cylinder(d: 33.3, h: 59.4)`.
- **Your own outlines**: `Outline(from: [0, 0], .line(to:), .corner(_:r:), .arc(through:to:), .curve(_:_:to:))`, where a `.corner` is a point the sides turn round with a radius, `Outline(corners: [([0, 0], r: 2), …])` for straight sides with round corners, `Outline([points])` for straight sides, and `.regular(6, acrossFlats: 5.5)` for a nut. `Loft([(z: 0, outline: a), (z: 8, outline: b)])` is a smooth skin through several with the same segments, and `Loft([(z: 0, profile: Rectangle(20, 20)), (z: 15, profile: Circle(d: 12))])` one through any sketches.
- **Sketch, then extrude**: any profile stands up with `Extruded(Slot(20, 6), h: 3)`, or `Slot(20, 6).extruded(h: 3)` at the end of a chain. `twist: 90` turns it on the way up, in degrees over the whole height, counterclockwise, around the sketch's origin; `scale: 0.5` makes the top half the size; `both: true` puts half the height below z = 0. `Circle(d: 6).extruded(upTo: dome)` stops where it meets another solid, which must cover the whole sketch.
- **Sketches from sketches**: profiles take the same words as solids. `.adding { }`, `.subtracting { }` and `.intersecting { }` combine them, holes included, `.rounded(3)` and `.chamfered(1)` work on every corner, and `.offset(by: -2)` moves every side in, or out when it is positive (`sharp: true` keeps the corners sharp). Extruding, cutting, revolving and sweeping take the result:

  ```swift
  let plate = Rectangle(60, 40).rounded(6)
      .subtracting { Circle(d: 5).at(x: 20); Circle(d: 5).at(x: -20) }
  plate.extruded(h: 4)
  Outline.regular(6, acrossFlats: 40).rounded(5).extruded(h: 60, twist: 90)  // round it first: a twisted edge is a spiral, not .vertical
  ```
- **Outlines from rules**, like a CAD sketch: draw lines and arcs, say how they relate, and a solver works out every point. They join end to start in the order you make them, and the outline works anywhere an `Outline` does:

  ```swift
  Outline(mirroredAcross: .y) {  // the right half, from the axis back to it
      let tube = Arc("tube"), bend = Arc("bend"), lid = Line("lid")
      tube.start == [0, -r]; tube.center == .origin
      bend.tangent(to: tube)  // no kink, whatever radius that takes
      bend.end == [halfW, straight]; bend.endHeading == 90
      lid.horizontal; lid.end.x == 0
  }
  ```

  The rules are `.horizontal`, `.vertical`, `.parallel(to:)` and `.perpendicular(to:)` for a `Line`, `.tangent(to:)` where two meet, and any equation with `==` of lengths, points, headings in degrees, an `Arc`'s `radius`, `center` and `sweep`, or `distance(a, b)`. `Arc(r: 2)` has a fixed radius, `Arc()` bends as much as the rules need, either way. A rule decided twice, sizes nothing decides, and rules that can't all hold are named in the notes. A sketch solves in well under a millisecond, so sliders drive the rules.
- **Turned and swept**: `Revolved(halfSection)` turns a sketch drawn as x from the axis and y up around Z, like a lathe; `degrees:` for part of a turn. `Swept(outline, along: .lines(points))`, `.smooth(points)` or `.helix(radius:pitch:turns:)` sweeps a profile along a path, for rails, handles, gaskets and springs; `Swept(Circle(d: 2), along: …)` for a round one.
- **`Cable(through: points, d: 1.7)`** is a round wire with soft corners.
- **Lettering**: `Text("FAHLO", size: 8, font: "Helvetica-Bold")` is a profile, so `.cut(on: .top, depth: 0.6) { Text(…) }` engraves it and `Extruded(Text(…), h: 1)` embosses it. Any font on the Mac, holes in letters included.
- **Bought parts**: `Imported("parts/pcb.step")` reads a STEP, IGES or STL file, relative to the Swift file that names it, once per change. Usually a `.ghost`. Its `.pieces` are the separate solids in it, each with the box around it (`min`, `max`), to make a case fit round the chips of a board; `Pieces(some)` shows a choice of them as one.
- **`.threaded(core:depth:pitch:from:to:)`** joins a right-handed 45° thread to a round core standing around Z. The turns are fixed to z = 0, so a screw and a hole drawn from the same height line up. OpenCascade often gets threads wrong without saying so, so each try is measured; turn the core (`.rotated(75)`) if a later cut would cross its seam.
- **`Stack(.up)`**, `.down`, `.left`, `.right`, `.front`, `.back`, with `spacing:`, places each solid against the one before, so positions follow the sizes. `Group` joins solids where they are. `if` and `for` work inside both.
- **Modifiers** `.offset(x:y:z:)`, `.rotated(_:around:)`, `.mirrored(_:)`, `.adding { }`, `.subtracting { }`, `.intersecting { }`. `.repeated(6)` is six copies turned evenly round the Z axis, and `.repeated(3, over: 180)` spreads them over half a turn, for a bar across the axis that makes two ribs each.
- **Edges by rule**: `.rounded(2)`, `.rounded(2, edges: .vertical)`, `.top`, `.front` (edges in that side of the bounding box), `.horizontal`, `.parallel(to: .x)`, `[.top, .bottom]` for either, `.top.excluding(.front)`, `.vertical.and(.front)`, `.straight`, `.circles`, `.curved`, `.longer(than:)`, `.shorter(than:)`, `.within(x:y:z:)`, or your own test. `.new` takes the edges the last boolean or `cut(on:)` made, such as a hole's rims, wherever the sizes move them. `.tagged("hole")` names a solid, and `.of("hole")` takes the edges along its surface however many steps later, wherever it is; `.at(.top)` after any rule keeps the edges furthest that way, so `.of("hole").at(.top)` is the hole's top rim even when the hole stops inside the solid. Edges that meet with different radii go in one step: `.rounded([(4, .vertical), (2, .top)])`, where an edge takes the first radius it matches; `.rounded(firstOf: [[…], […]])` tries other radii when OpenCascade fails on the first, and `.ifAny` after a rule drops the note when no edge matches. `.withoutSeams()` before it removes the lines between flush blocks.
- **Chamfers and drafts**: `.chamfered(1, edges: .top)` bevels at 45°, `.rounded(from: 1, to: 4, edges: …)` grows along each edge, `.drafted(2)` tilts the upright sides inward going up for moulding.
- **Sides**: `.hollow(wall:open:)` is OpenCascade's shelling. `.cut(on:from:depth:)` cuts `Rectangle`, `Circle` and `Slot` profiles through one side, drawn as you look at it, through the hollow's wall by default; `depth: 5` is 5 mm deep. `.extrude(on:from:h:)` is the opposite: it raises them from the side, `.extrude(on: .front, h: 1) { Text("C2C") }`.
- **Planes and faces**: `.placed(on: Plane(at: [0, 0, 20], facing: [1, 0, 1]))` moves a solid from the ground onto a tilted plane. `.cut(onFace:depth:)` and `.extrude(onFace:h:)` draw on one flat face, from its middle, picked by what it is: `.sloped`, `.facing([1, 0, 1])`, `.on(.top)`, `.of("boss").at(.top)` for a tagged solid's, or your own test. The other way, `solid.section(z: 10)`, `solid.section(on: plane)` and `solid.outline(ofFace: .on(.top))` give a sketch from a solid, for a gasket or a sleeve that fits.
- **Roles**: `.part("cup")` names a part that is made, `.ghost("battery")` one that is only shown. `let shell = body.once()` makes a solid that several parts use only once.
- **Measuring**: `solid.volume`, `solid.size`, `a.gap(to: b)`, `a.overlap(with: b)`, `solid.walls(thinnerThan: 1.2)`, where the walls are thinner than that and how thin the thinnest is, and on a build `built.volume(of: "cup")`, `built.size(of:)`, `built.gap("cap", "battery")`, `built.clashes()`, every pair of parts that overlap, and `built.fits(within: 0.2)`, every pair that overlaps, touches or is nearer than 0.2 mm.
- **Geometry doesn't throw.** A step OpenCascade refuses is left out and reported in `issues`; a rounding that is too big is tried smaller first. Pass them to `notes` and the viewer shows them.
- **Both ways to OCCTSwift**: a raw `Shape` goes anywhere a solid does, `.applying { $0.something() }` runs any OCCTSwift operation, and `solid.shape` or `solid.build()` gives plain `Shape`s back.

`build()` gives the parts by name, ready for the `Assembly`:

```swift
let built = Group {
    cup.part("cup")
    enclosure.battery.ghost("battery")
}.build()
a.parts = built.printed
a.references = built.ghosts
a.notes += built.issues
```

### Picking edges in the viewer

Writing an edge rule by hand is fiddly, so let the viewer write it. Put the caret in a `.rounded(…)` or `.chamfered(…)` call, then ⌥-click (Option-click) the model: on an edge, that edge; inside a face, the edges round it. ⇧⌥-click adds more to the same rule. The call's `edges:` is replaced with the shortest rule that takes exactly those edges, and they're drawn in orange on the model; ⌘S saves it. With the caret anywhere else, the rule is written at the caret, from the part as it is made.

The edges are found where the call is, before the steps after it, and the rule is made of words about what they are: the sides of the solid at that step (`.top`, `.front`…), `.vertical`, `.horizontal`, `.circles`, `.new`, the solids you tagged (`.of("hole")`), combined with `.and`, `.excluding` and `.at(side)`. So it keeps taking the same edges when a slider changes the sizes. Tag the tools you cut and add, like `Cylinder(d: 3, h: 20).tagged("screw")`, and picks round them come out as `.of("screw")`. When no rule fits, it falls back to `.within(x:y:z:)` around where the edges are now, and says so, since that won't follow the sizes. It needs a model whose `body` is written with Shapes, and builds the clicked part up to that call, so it takes a moment.

### Instant preview

When the model's `body` is written with Shapes (a `var body: some Solid`, or a `func body(...)` whose arguments all have defaults, in `Model`), the viewer shows each slider position at once, before OpenCascade builds anything. The runner describes the tree as signed distance functions, which takes about a millisecond, and the viewer raymarches it on the GPU (WebGL2 in the browser, Metal in the Mac app) until the draft's meshes arrive. Code2CADCore's `SketchShader` turns the tree into the shader's distance functions for both. A dashed **Instant preview** badge says it's on screen; its tooltip lists what it shows differently. Turn it off with *Instant preview while sliding*. When a part is isolated and the `body` takes `only:` (like `func body(only: Set<String>? = nil)`), the preview describes just the shown parts too, so a big model previews as fast as the part you're working on.

- **Exact**: the building blocks, `Extruded` with its twist and scale, `extrude(on:)`, `Revolved`, lettering, `Stack`, placing, mirroring, the booleans, `cut(on:)` profiles, and rounding `.all`, `.vertical`, `.top`, `.bottom` or `.horizontal` edges of a box or a cylinder.
- **Close**: curves of an `Outline` are drawn as short lines, a `Loft` goes straight from outline to outline, without the ones and the points that change it less than 0.02 mm, a `Cable` has tight corners; `hollow` on anything but a single block; a rounding that is too big is clamped rather than retried smaller.
- **Not drawn**: threads; chamfers, drafts, other edge rules and several radii in one step show sharp or upright; what is cut into or raised from a face with `onFace:` is left out; `Swept`, `Imported`, a `Loft` through sketches and `extruded(upTo:)` keep their mesh from the last build; `.applying` steps are skipped, and a part containing a raw OCCTSwift `Shape` keeps its mesh from the last build. Edges aren't outlined. On a high-resolution screen the preview draws fewer pixels while it can't keep up.

`Examples/cube` is the smallest model, a cube with rounded edges: start there. `Examples/lsh20` is a round case for a D cell: each part is a `Solid` with its own sizes and a `var body`, the sizes the parts agree on are in one `Enclosure` struct, and the `Model` hands them out and puts the parts in place, so any part also builds on its own. Its `Requirements.swift` asks for a thinnest wall and room around the cell: drag *Lip wall* below 1 mm or above 1.4 mm to see one fail. `Examples/pen-cup` is a twisted cup made from one sketch. `Examples/wrench` is drawn flat first, by joining, rounding, growing and cutting sketches, then made thick both ways from the middle. `Examples/phone-stand` draws a shelf on a sloped face and ends its posts where they meet the back. `Examples/plug` and `Examples/cam-cover` are covers for flat-pack furniture, a push-in plug for a screw hole and a snap-in cover for a cam lock. `Examples/bottle` shows most of the DSL in one model: a revolved bottle with a threaded neck, and a knurled cap with the matching groove, a chamfered lead-in, engraved lettering and a swept loop: `c2c Examples/bottle`. A project of your own depends on this repository for it, `.package(url: "https://github.com/s4cha/code2CAD.git", branch: "main")` and `.product(name: "Shapes", package: "code2CAD")`, and c2c compiles it with the model.

## Parts: standard parts with their real sizes

`Parts` is a library of standard hardware written as Shapes solids, so a model can import it like any SwiftPM product. Each part takes its sizes from the standard's tables, and the holes for it come from the same tables, so a screw, its hole and its nut always agree:

```swift
import Parts
import Shapes

Box(60, 40, 12)
    .subtracting {
        Hole.counterbore(.m3, depth: 12).at(Pattern.corners(50, 30)).offset(z: 12)
        Bearing(.b608).seat(through: 5).offset(z: 12)
    }
SocketHeadScrew(.m3, length: 16).at(Pattern.corners(50, 30)).offset(z: 12 - 3).ghost("screws")  // seated in the bores, for the clearance checks
```

| | |
|---|---|
| Sizes | `Metric` M2 to M12: coarse pitch (ISO 261), tap drill, clearance holes close, normal and loose (ISO 273), `ScrewLength.longest(upTo:)` |
| Screws | `SocketHeadScrew` (ISO 4762), `ButtonHeadScrew` (ISO 7380-1), `CountersunkScrew` (ISO 10642), plain or with a real thread (`threaded: true`) |
| Nuts and washers | `HexNut` (ISO 4032, or thin ISO 4035), `Washer` (ISO 7089), `HeatSetInsert` (common tapered inserts, M2 to M8) |
| Holes | `Hole.clearance`, `.tap`, `.counterbore`, `.countersink`, `.insert`, `.nutTrap`, `.drilled`, placed with `.at(Pattern.corners / circle / row)`, `row(_:spacing:along: .y)` for a column |
| Bearings | `Bearing` (MR63 to 6202, with `seat(fit:through:)`), `LinearBearing` (LM6UU to LM12UU) |
| Extrusion | `Extrusion(.p2020 / .p2040 / .p2060 / .p2080, length:)`, slot 6, M5 bore |
| Connectors | `USBC.cutout()`, `.plugCutout()`, `.receptacle()`; `JST(.ph / .xh, pins:)` with `cutout()` and `header` |

Screws and holes start at z = 0, the surface they go into, and go down. A size a standard doesn't have, like an M2 button head, builds nothing and says so in the notes. A slider can choose the size: `// code2cad: 3, 4, 5 Screws: Size` over `var size: Double = 3`, then `Metric(size)`. A project uses it with `.product(name: "Parts", package: "code2CAD")`; it depends on Shapes only, so the two can move to their own package together.

## How it works

`c2c` writes a small package in your project's `.build/code2cad-harness`. It compiles your files (except `main.swift`) together with a generated runner that reads the marked sizes, so your types don't need to be `public` and your package never imports code2CAD.

The viewer's own logic, what the browser page and the Mac app show beside the model, is plain Swift in `Code2CADCore`'s `Viewer` folder, with tests: which sizes a layer's code reads, which colour mark paints each part, where each size's number is in the code and what the last commit had, the fit list, where an ⌥-clicked edge rule goes, completion, the wording of requirements, which surfaces a size changes, and the instant preview's distance functions (GLSL for the page, Metal for the app). The page asks the server for it (`/view`, `/fits`, `/complete`, `/rule/call`, `/rule/edit`, `/nudge`), and the Mac app calls it directly, so both are thin skins over the same engine.

## Licence

MIT. The viewer includes a copy of three.js (MIT, see `Sources/Code2CAD/viewer/vendor/LICENSE`). OCCTSwift and OpenCascade are LGPL 2.1 with an exception, see their repositories.
