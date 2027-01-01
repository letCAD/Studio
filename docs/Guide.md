# letCAD Studio guide

Back to the [README](../README.md).

## What you get

- A slider for every size you mark, a draft in a few seconds, then the exact model
- Colours in the code too, `let color = "#e8994a"`, changed with a colour picker without a rebuild
- Click an edge or a face to get its rule: with the caret in a `.fillet` or `.chamfer`, ⌥-click the model and the call gets the shortest rule that takes those edges, such as `.of("hole").at(.top)`, written by what the edges are so it still takes them when the sizes change
- The code next to the model: click a part to see its code, click a number to change it. While the code is hidden it stays hidden, whatever you click or change on the model. Moving a slider writes its value into your Swift file when you let go, so git shows the file as changed (⌘Z undoes)
- Click a part from letCAD's Parts library, such as `HexNut(.m6)`, and its own code is in a tab beside yours, to read: how the nut is drawn and its table of sizes. Your line that places it stays the one to change
- Double-click a part's name in the list, or right-click it, to rename it: its struct, its file, `code2cad.json`, `simulation.json` and the `requirement` marks change with it (⌘Z undoes it all)
- **+** in the list of parts, or a right-click beside the model, adds a cube or a cylinder beside the model: a Swift file with sliders for its sizes, and a line in the assembly, which is made if there is none (⌘Z takes it away again)
- Right-click a part and choose Use as reference only: it's still shown and the others are checked against it, but it isn't something you make. Make this part turns it back. It writes or takes away `.ghost()` on its line in the assembly
- Right-click a part and choose Duplicate or Mirror: a second line in the assembly, `Post().offset(x: 32)` or `Post().offset(x: 12).mirrored(.x)`, made by the same struct, so both change together. Repeat… draws the copies on the model before it writes them at the end of the part's line: four corners, `.at(Pattern.corners(width - 16, 44))`, a row, `.at(Pattern.row(3, spacing: 20))`, or around the middle, `.repeated(6)`. From a post in a corner, it works out the other three, also from formulas. The sizes can be numbers or formulas with the assembly's own. For the corners and rows it adds letCAD's Parts to `Package.swift` where the model doesn't use it yet, and a model of one solid gets an assembly (⌘Z undoes it all)
- Right-click a part and choose Delete, or select it and press ⌫: its lines in the assembly, its struct with its file, and its name in `code2cad.json`, `simulation.json` and the requirements go in one step, and ⌘Z brings all of it back. Of several on lines of their own only that one goes. Those a pattern makes are one line, so they go together. A part that other code still uses stays, and the viewer shows where that is
- The chamfer and round icons on the right, or the keys C and F (for fillet): click an edge or a face, ⇧-click for more, double-click for the whole part, then Enter. It writes `.chamfer(chamfer, edges: …)` in the part's code and gives it a slider, `var chamfer = 1`; rounding writes `.fillet(rounding, edges: …)`. Untick Variable for the number itself (⌘Z undoes)
- The hollow icon beside them, or the key H: click the face to leave open, ⇧-click for more, and give the wall. It writes `.hollow(wall: wall, open: .top)`; `Closed inside` leaves none open. Rounded or chamfered edges can make it fail, so hollow first, then round
- Click a number in the code and choose Create variable: the 3 of `.fillet(3)` becomes `rounding`, with `var rounding = 3` and its slider beside the struct's other sizes. Untick Slider for a constant, `let rounding = 3`. When the struct has the same number elsewhere, tick the places where it is the same size. When a size of it has that value already, choose that one (⌘Z undoes)
- The push and pull icon beside them, or the key P: click a face, then drag it or its arrow out or in, or type the size and press Enter. It changes the number of your code that moves that face: a slider, a constant, or one written where it's used, the 12 of `Box(60, 40, 12)`. Where several do, it takes the one that moves the least else, and the list has the others. Only this face, in the same list, leaves the rest where it is: it writes `.extrude(on: .top, h: 4) { Rectangle(64, 44) }`, or `.cut(…, depth: 4)` when you push it in, with the outline of the face at the end of the part's body. Pull that face again and its `h` changes. Round faces only follow a number (⌘Z undoes)
- The hole icon beside them: click a surface, drag the hole into place, then Enter. It is a round hole, a screw's clearance hole, a USB-C opening, a slot or a rectangle, and it writes `.cut(on: .front, from: .bottom) { USBC.cutout().at(y: 6) }` in the part's code; the next one on that side goes in the same cut. It stops at the middle of the side and at every half millimetre, and x and y take any number. `from` says what they are measured from, so what stays when the part gets larger. Through this wall leaves the one behind it whole. A round hole gets a slider, `var hole = 5`, unless you untick Variable. For screws and USB-C it adds letCAD's Parts to `Package.swift` where the model doesn't use it yet (⌘Z undoes it all). On a round wall it goes straight in from the front, back, left or right; for sloped faces, use the sketch
- The sketch icon above them, or the key S: click a flat face, sloped ones too, and the view turns to it. Draw with lines (L), arcs (A), rectangles (R) and circles (C), and type a length, an angle or a diameter as you draw; a shape inside another one leaves a hole in it. V picks a shape to drag it, or click a dimension to change it. Extrude… then asks how far: pull the arrow out of the face to add, into the part to cut, or cut through all. It writes `.extrude(onFace: .facing(.top), h: bossHeight) { Rectangle(bossWidth, bossLength).at(x: 4, y: 0) }` in the part's code, or `.cut(…)`, with a slider for each size unless you untick Variables (⌘Z undoes it all). Round faces can't be drawn on
- The move icon beside them, or the key M: drag a part to slide it along the side you took it by, or click it and pull an arrow to move it one way. It stops where it touches another part, where it is in line or centred with one, and at round numbers in the code; hold ⌥ to move it freely. Letting go writes it in the assembly, `Lid().offset(z: 20)`. A size keeps its name, so `z: wall` becomes `z: wall + 5`, and what comes to 0 goes. What is in a container moves with it. A part placed by a loop, or in something that is turned, is moved in the code (⌘Z undoes)
- The x and π icons under those name the sizes on the model: x each size with a slider beside the surfaces it changes, `radius = 20`, and π each `let`, with the requirements. An arrow runs along the whole size, a width from one side to the other or a radius from the middle, and gets longer as you pull it. A size that can't be drawn so has a short arrow on a surface it moves. Click a name to change its value, or pull its arrow; an `enum` lists its cases there, to pick one. With a part selected, only what changes that part is named. Advanced sizes are left out, unless you turn on **Advanced sizes on the model** in the settings
- Saving a Swift file rebuilds the model, with the first compile error shown on the page; when only numbers changed, it doesn't wait for the compile
- Thin lines along the parts' edges over the shaded faces, as CAD apps draw them, fainter where a fillet runs into its face
- A Template menu for the named versions in your code, `static var rake: Fin { Fin(height: 118, sweep: 38) }`: it moves the sliders to that version's values, and you go on from there
- While you drag a size, a faint outline of the old shape, and the overall size and volume before and after
- Pink marks on what a size changes, layers with an opacity slider, a section cut, an exploded view
- The explode icon, or the key E: a tap lets the parts glide apart, and another brings them back together. Hold E and scroll to set how far, which the next tap goes to as well. Parts lift off each other in order. To choose where they go yourself, give them an `explode` in `code2cad.json`: then only the parts that have one move
- **Export**, below the icons at the right, downloads the whole model: 3MF for printing, with every printed part named, coloured and laid out on the bed, STEP for CAD, with the parts where they belong and the bought ones too, or one STL laid out as the 3MF. For one part, right-click it
- Checks: each part is one valid, watertight solid, and no two parts overlap
- A part or a change described in words, written by the AI model you choose with your own key, see [Ask](#ask)
- Tests of how far a part bends when it is pressed or pinched, set up by clicking the model, see [Tests](#tests)
- Requirements written in the code, such as a thinnest wall or the room around a battery, listed with ✓ or ✗ after each exact build, first under Constants in the browser and above the sliders in the Mac app, and ✗ fails `letcad build` and CI

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/letCAD/Studio/main/install.sh | sh
```

[The script](../install.sh) downloads Studio to `~/letCAD-Studio`, or to `STUDIO_DIR` (`curl … | STUDIO_DIR=~/elsewhere sh`), runs `make install` and `make launcher` there, and adds `~/.local/bin` to your PATH if it isn't in it. On a Mac without Swift it opens Apple's installer for the command line tools and waits for it. On Linux it needs Swift 6.3 or later, which [swift.org](https://www.swift.org/install/linux/) has: Swift 6.2 makes programs there that crash on a part that holds others. Run it again to update.

With Homebrew, on a Mac:

```bash
brew tap letcad/studio https://github.com/letCAD/Studio
brew install letcad/studio/letcad
```

It builds the last release, which takes 5 to 15 minutes; the script installs the newest code instead, and so does `brew install --HEAD letcad/studio/letcad`. The full name tells Homebrew that you trust this formula. For the app, make a link to it, which stays right after an update:

```bash
mkdir -p ~/Applications && ln -sfn "$(brew --prefix letcad)/letCAD Studio.app" ~/Applications/
```

`brew upgrade` updates Studio to a new release, and `brew upgrade --fetch-HEAD letcad` one installed with `--HEAD` to the newest code. `brew uninstall letcad` removes it, then delete the link. Install it with Homebrew or with the script, not both: the `letcad` found first on your PATH is the one that runs.

Or from a clone, without Homebrew:

```bash
git clone https://github.com/letCAD/Studio.git
cd Studio
make install
```

`make install` links `letcad` into `~/.local/bin` (`make install PREFIX=/usr/local` for another place) and keeps using the clone, so `git pull` and `make install` again to update, and keep the folder where it is. `make uninstall` removes the link and the app below. `c2c`, the first name of the command, still works too.

`make launcher` puts letCAD Studio in `~/Applications`: an app that starts Studio without a terminal and opens the page to choose a model, with the examples, in your browser. Click its Dock icon to open the page again; quitting it stops Studio. On Linux it is among your desktop's applications and runs in a terminal window; closing that stops Studio.

Either way you get the `letcad` command. On a Mac it needs Apple silicon and Swift 6.2 or later (Xcode 26 or its command line tools) and on Linux Swift 6.3 or later, because it compiles the project you open.

## Use

```bash
letcad
```

opens your browser at http://localhost:8787. Inside a project it shows the project. Anywhere else it shows the start page: **New** makes a project of one solid, **Open…** asks for a folder, and below are your recent projects and the examples. New projects are saved in `~/letCAD-Projects`, and so is the copy an example opens as: the original stays as it came, and a click on it again opens the copy, or a new one once you changed that. Set `LETCAD_PROJECTS` for another folder. Any folder or file inside a project can be opened. With a project open, **Open** at the top left does the same in the same tab: New or example… goes to the start page, Open folder… (⌘O, or Ctrl+O on Linux) and the recent projects open there and then. A folder that holds several models opens the one used last, and the files panel shows the others. Each model there, and each recent project, has a small picture of its last build beside its name, to tell them apart before opening one; a project that was never built has an icon. If another model is already shown on that port, it uses the next free one; the same model just opens again. The first time a project is opened takes some seconds, to compile it. The examples open at once, see [How it works](#how-it-works).

- `letcad [view] [project] [port] [--no-open]`: the viewer, for the current folder by default
- `letcad build [project] [folder] [--params file] [--draft] [--prebuilt]`: writes the STL files to `project/out/stl`, the 3MF files to `project/out/3mf` and the STEP files to `project/out/step`, and runs the checks, without the viewer. Reference parts, `.ghost()` in the code, go in a `reference/` folder in `stl` and `step`, they have no 3MF since they aren't printed, and a draft writes no 3MF or STEP. `project/out/plate.3mf` has every printed part for a slicer: each an object with the part's name and colour, side by side and standing on the bed the way up it is modelled, so turn and arrange them in the slicer. The lines the viewers draw along the edges are in `project/out/edges`. It also writes `project/out/assembly.step`, the whole model for a CAD app: one assembly named after the model's `title`, every part an instance named after it and in the colour the viewer paints it (a colour in the code, then `code2cad.json`'s for the part, then its layer's), and the bought parts in a `reference` sub-assembly. It is in millimetres, as AP214 like the part STEPs, since Kernel doesn't write AP242. A focused build, of only some parts, writes none. `--prebuilt` also keeps the shapes for who opens the project next, see [Prebuilt models](#prebuilt-models)

Try it on the examples. From the start page each opens as a copy; in a terminal the original itself opens: `letcad Examples/cube`, `Examples/cube-in-box`, `Examples/box`, `Examples/battery-case`, `Examples/plug`, `Examples/cam-cover`, `Examples/pen-cup`, `Examples/wrench`, `Examples/phone-stand`, `Examples/key-cover`, `Examples/screw-mount`, `Examples/syringe-holders`, `Examples/toy-brick`, `Examples/gridfinity-bin`, `Examples/link-arm`, `Examples/pipe-clip`, `Examples/gusset`, `Examples/bearing-block`, `Examples/gear`, `Examples/surf-fin`, `Examples/air-duct-adapter`, `Examples/planetary-gearbox`, `Examples/robot-gripper`, `Examples/drone-frame` and `Examples/bottle` for ones written with letCAD, and `Examples/controller` for one built on Parts (`plug` and `cam-cover` use its `Hole.drilled` for their panels). Without installing, run `swift run c2c Examples/box` in this folder.

### Prebuilt models

A project somebody just cloned has to be compiled before it shows anything. To let them see the model at once, build it with

```bash
letcad build enclosure --prebuilt
```

and commit the `prebuilt` folder that appears in the model's folder, or don't: it's yours to choose, and nothing needs it. Whoever opens the project first then sees the model right away and can turn it, while their computer compiles the code. Sliders, exports and tests work once that is done, and the model built there takes its place.

- **What's in it**: the triangles and edge lines of each part, and what the page says about them. No STEP or 3MF, which are the large ones, and no program, so it works on any Mac or Linux, in any folder.
- **Keeping it up to date**: once the folder is there, every `letcad build` of the model into `out` updates it. Only files of parts that changed are written, so a build that changes nothing leaves git clean. A Mac and a Linux computer make slightly different files of the same model, so commit them from one kind. Changing the model in the viewer doesn't touch it.
- **When it's out of date**, the older model is shown while the code compiles, then the right one. Nothing else is made from it.
- **A model that takes minutes to check**: `letcad build enclosure --prebuilt --quick` checks for clashes on the triangles, as the viewer does. Then a line or two in `report.json` can differ between builds of the same model, where two points are equally near.
- Delete the folder to stop.

If `Package.swift` lists what a target leaves out, as in `exclude: ["code2cad.json", "out"]`, add `"prebuilt"`: `swift build` warns about files it doesn't know. Studio's own library has to be there, which `make install` sees to; after an update without it, the first project opened compiles that first, without a model to look at.

### On Linux

The browser viewer and `letcad build` do everything they do on a Mac. Where this guide says ⌘, press Ctrl, and Alt for ⌥. Choosing a folder in a window uses `zenity` or `kdialog`, one of which most desktops have. Engraved text uses the fonts you have installed: `fonts-liberation` has the one that stands in for Helvetica, whose letters have the same widths but a slightly different shape, so an engraved part isn't exactly the one a Mac makes.

### The Mac app

The same viewer as a native Mac app, also called letCAD Studio, in SwiftUI with the model drawn by SceneKit (Metal). The browser viewer keeps working as before, and both can show the same model at once.

```bash
make app            # builds .build/letCAD Studio.app, open it or drag it to Applications
swift run code2CADApp   # or straight from this folder
```

The app that `make launcher` puts in `~/Applications`, which opens the browser, has the same name and icon. Drag this one to the main Applications folder to have both; in `~/Applications` it takes the launcher's place, and `make launcher` then leaves it there.

- Open a project with ⌘O, from Open Recent (shared with `letcad`'s start page), or by dropping its folder on a window. A folder that holds several models offers a list.
- File → New from Template (⌘N) copies one of the examples as a new project.
- The left panel is the browser's: **Sizes**, **Files**, **Fit**, **Ask** and **Tests**, one at a time, with a dot on an icon when something in it is wrong. ⌥⌘L hides it. As in the browser, a model in Files and a project in the **Open** menu has a small picture of how it was last built. The gear under it has the settings: rebuild after each change, instant preview, build timing, and light or dark.
- **Show checks**, behind the gear here and in the browser, hides what the checks found when it is off: requirements that aren't met, and parts that overlap or come too close. Errors in the build are still shown.
- Sizes as sliders, menus and switches, with a draft while you drag and the exact model after, the requirements under them with ✓ or ✗, and advanced sizes folded away. Parts with their colours, to hide, show alone, or export one as 3MF, STL or STEP.
- Look around as in the browser: drag to turn the model, two-finger click and drag (the right button) to slide it, or hold ⇧, ⌃ or ⌘ while you drag, and scroll or pinch to zoom.
- Right-click a part, on the model or in the list, to rename, duplicate, mirror or delete it, or to use it as reference only. ⌫ deletes the selected one. **+** in the list adds a cube or a cylinder.
- The tools are the browser's icons, down the right side: point at one for its name. Under them the view cube turns with the model: click a face, an edge or a corner to look from there, and the house to go back.
- **Explode**, among the tools, or the key E, shows the parts apart: a tap lets them glide apart or back together, and holding E while you scroll sets how far, as in the browser.
- **Variables** and **Constants**, among the tools, the x and π icons, name the sizes on the model. Click a name to type a value or pick one, or pull its arrow: ⇧ for steps of 0.1, Escape to leave it as it was.
- **Chamfer**, **Round** and **Hollow**, among the tools, or the keys C, F and H: click an edge or a face, ⇧-click for more, double-click for the whole part, then Return. It writes the same code as the browser.
- **Hole**, beside them: click a surface, drag the hole into place, then Return. The shapes, places and depths are the browser's.
- **Sketch**, beside it, or the key S: click a flat face and draw on it, then **Extrude…** adds it to the part or cuts it out. The shapes, the keys L, A, R, C and V, and the typed dimensions are the browser's; hold ⌥ to draw without snapping.
- **Push or pull a face**, beside it, or the key P: click a face, then drag it or its arrow out or in (⇧ for steps of 0.1), or type the size and press Return. As in the browser, the list says which number of your code moves the face, and has the others and **Only this face**.
- **Move**, beside it, or the key M: drag a part along the side you take it by, or click it for arrows that move it one way. As in the browser, it stops against, in line with or in the middle of other parts, and at round numbers; hold ⌥ to move it freely. **Repeat…** in the right-click menu draws copies in four corners, a row or around the middle before it writes them.
- **Measure**, among the tools, or the key I: click a corner, an edge or a face for its length, diameter or area, and a second one for how far the two are apart; hold ⌥ for any point on a surface. As in the browser, the numbers follow the sliders, and are those of the parts put together while they are shown apart.
- The **Sketch** button above the view cube, when a model has a flat shape, or a click on a flat step, shows the sketch in place of the model, with its rules, and takes sizes, points and new rules as in the browser, see [2D sketches](#2d-sketches).
- **Tests**, in the left panel, says how far a part bends when it is pressed or pinched, and draws it bent, see [Tests](#tests). What a part is made of is in its right-click menu.
- **Ask**, in the left panel, makes a part or a change you describe in words, and shows it before it's in your code, see [Ask](#ask).
- ⌘Z takes back any of these, a slider, a template or a colour, and ⇧⌘Z does it again. While you type in the code it undoes the typing first.
- The model's code on the right, with Xcode's colours for Swift, ⌘S to save and rebuild, ⌘/ to comment, ⌘[ ⌘] to indent, and completion with Esc or ⌃Space.
- **Export**, below the icons at the right, saves the whole model as one 3MF, STEP or STL file, as in the browser. ⌘E exports every part as 3MF, STL and STEP, all the printed ones as `plate.3mf`, and the whole model as `assembly.step`, with the checks (`letcad build` with the sizes shown), ⌘R rebuilds, ⌘0 fits the model, ⇧⌘B opens the same model in the browser, ⇧⌘X in Xcode.

Like `make install`, the app keeps using this folder: it runs this folder's `letcad` for each window, which compiles the model and builds it, and reads the same JSON as the browser page. It has what the browser page has beside the model: slider values written back into the code, the Template menu, the instant preview while a slider moves or you type a number in the code (raymarched in Metal), ⌥-click edge rules, a section cut, the Fit list with its clashes drawn on the model, and hovering a size's eye to see in pink what it changes, explode, isolating a layer or a part (changes then build only it), the layers with their eye, colour picker and opacity, the named views, the package's file tree, and clicking a part, a size or a requirement to see its code.

Its code editor completes as Xcode does, with SourceKit-LSP, the language server that comes with Xcode and its command line tools (`xcrun sourcekit-lsp`): the list opens as you type and after a dot, with what the model's package, letCAD and Swift offer at the caret; Return or Tab takes an entry, its arguments become `<#placeholders#>` that Tab goes through, and Esc or ⌃Space asks. The first answers wait for SourceKit-LSP to read the package; until then, or without it, the browser's word list answers.

## What your project needs

**With letCAD, only the parts.** A Swift package with a library target that depends on LetCAD, and one struct in it:

```swift
import LetCAD

struct Cube: Solid {
    var side = 60  // 10...80
    var body: some Solid { Box(side) }
}
```

There is no `Model`, no `main.swift`, and `code2cad.json` is optional. A model of several parts says how they go together in one more file, by habit `Assembly.swift`:

```swift
struct BatteryCase: Assembly {
    let wall = 2
    var clearance = 2.0  // 0...5
    var battery = Battery()

    var radius: Double { battery.radius + clearance }

    var body: some Assembly {
        battery.offset(z: wall).ghost()  // bought, only for reference
        Cup(radius: radius, height: battery.height, wall: wall)
        Cap(radius: radius, wall: wall).offset(z: wall + battery.height)
    }
}
```

A part describes only itself: it takes the sizes it needs, never another part. The assembly holds the sizes they share and puts them in place. A part around others takes them as content, `Container { Cube() }`: see `Examples/cube-in-box`.

Each solid in the body is a part and a layer, named after its struct and in its colour. Sliders work wherever the struct is made, so a part made inside a `body` keeps its own. They set the number written in the code: a size passed in, `Cube(side: 30)`, stays what was passed. A draft leaves out threads, the slowest step, and **Build only this** builds only the parts shown. When a package has several assemblies, `"model": "BatteryCase"` in `code2cad.json` says which to show.

**With Kernel directly, the shapes under letCAD, or for a build of your own**, a Swift package that depends on `Kernel`, a product of the letCAD package, with a model type, `Model` by default, holding every size, with a `build(draft:)` that returns the parts:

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

**A comment on each size the viewer can change**, above it or at the end of its line. In a model with a `build(draft:)`, the struct must be reachable from it through `var name = Type()`:

```swift
struct Body {
    var width = 40   // 10...100
    var rounded = true
    var screw = 4    // 3, 4, 5, 6, 8 Screw size
}
```

That's `// <min>...<max> <Label>`, or a list of numbers separated by commas when only those values make sense, such as standard screw sizes or sheet thicknesses. A list shows as buttons side by side, or as a menu when it has more than six values, and `letcad build --params` refuses a value that isn't in it. The struct name is the group, unless you name another in front of the label: `// 3, 4, 5 Screw: Diameter`. Write `// advanced: 0...0.5 Slip fit` for a tuning size: it is folded away under **Advanced** at the end of its group until you open it, and isn't named on the model unless the settings say so. Only the numbers marked like this become sliders.

A `var` that is `true` or `false` is a switch, without a comment, and your code can say `if rounded { … }`. Flipping it writes `true` or `false` into the code. Its name is the label; `// toggle: Rounded corners` gives it another, and `// advanced` folds it away. Make it a `let` or `private` to keep it out of the viewer. Older models with a number that is 0 or 1, `var rounded = 1  // toggle`, still get their switch.

**Choices with names are an `enum`.** A `var` that holds one of your own enums shows its cases by name, without a comment, and picking one writes it into the code:

```swift
struct Fin: Solid {
    enum Tabs: String { case two = "Two tabs", fcs = "FCS II", futures }

    var tabs = Tabs.futures     // or: var tabs: Tabs = .futures
}
```

A case is called by its name in words, or by the text it is given, as `fcs` is here. `// choice: Fin tabs` gives the choice another label, and `// advanced` folds it away. It can be any enum in the model's own code with two or more cases that carry no values; it needs no `String` or `CaseIterable`. Your code says `switch tabs { … }`, so Swift tells you when a case is missing. A few short names show as buttons side by side, others as a menu, and `letcad build --params` takes the case's name: `{"tabs": "fcs"}`. As with a switch, a `let` or `private` keeps it out of the viewer.

**Counts are an `Int`.** `var rows: Int = 2  // 1...6` gets a slider that moves in whole steps and only writes whole numbers.

`var width = 40` is a size, and stays one when a slider writes 40.5 into it; `var width: Double = 40` works as well. In a file that doesn't import LetCAD, write `40.0` or the type, because Swift makes a bare `40` an `Int` there.

The label can be left out, and the name in the code is used: `var wallWidth = 2  // 1...10` is called "Wall width", and so are `// toggle` and `// requirement` with nothing after them.

The comment goes on the line directly above its `var` or `let`, or at the end of that line, `var width = 40  // 10...100`. With one in both places, the one above counts. The `var` or `let` holds a plain number (or a `"#rrggbb"` for a colour). When it isn't, or when the comment doesn't read like one of these, it is an ordinary comment and nothing is said about it. So if a slider or a requirement doesn't show up, check those lines.

Models written with the older `// code2cad: 10...100 Body: Width` comments keep working.

**Optionally, templates**: named versions of a solid, as plain Swift beside it. Write only what differs:

```swift
extension Fin {
    static var rake: Fin { Fin(height: 118, sweep: 38) }
    static var pivot: Fin { Fin(height: 112, sweep: 22) }
    static var tallRake: Fin { var fin = rake; fin.height = 140; return fin }
}
```

They are in the **Template** menu above the sizes. Choosing one moves the sliders to its values and writes them into the code, as if you had slid each of them (in the browser, ⌘Z undoes them together). Nothing is fixed after that: slide on from there, and the menu says *Rake, changed* until you choose it again. Your template in the code stays as it was.

A size the template doesn't set stays where it is, as in Swift, so `rake` above leaves your tabs or thickness alone. When another template does set it, a line under the menu says so: give all of them the same sizes if you want each to start afresh. The values are plain numbers, `true` or `false`, or an enum's case such as `.futures`, for sizes with a slider and inside its range. If one can't be read, the menu says why.

**Optionally, requirements in the code**: what the design must meet rather than a size to try, such as a strap width, the thinnest wall you can print, or the room kept around a battery:

```swift
struct Strap {
    // requirement: Width
    let width = 25.0
}
// requirement: wall(cup, cap) Print: Thinnest wall
let thinnestWall = 1.0
// requirement: gap(battery / cap) Battery: Room around the cell
let batteryRoom = 0.4
```

That's `// requirement: <Label>`, followed by a `let` or `var` with a number, not a formula, at the top level or in any type. Its group is the type it is in, `Strap` here, or the one written in front of the label, like `Print:`. A plain one drives the geometry, like the strap width your code reads, and is only shown. `wall(parts)` checks that the parts are nowhere thinner, `wall()` every part you make. `gap(a / b)` checks that the two are at least that far apart, a single name every pair it's in, several separated by commas, `*` matches anything. The viewer lists them in a **Requirements** panel above the sliders, read-only: changing one is done in the code, on purpose. After each exact build a checked one gets ✓ with the thinnest wall or the nearest gap found, or ✗ with where it fails, drawn on the model; click it to look there and to see its line in the code. A requirement not met is a problem, so `letcad build` exits with 1 and CI fails. Drafts and focused builds don't check them.

In the viewer they are measured on the meshes, in a moment, like the clashes. Where a gap is within a few hundredths of a millimetre of what you ask for, the exact surfaces there are measured too. If that would take more than two seconds it gets ? instead, too close to tell. **Check**, in the **Fit** list, measures the exact shapes, as `letcad build`, exporting everything and CI always do.

The wall is measured with rays sent straight into each part from points all over its surface, about half the wall apart: how far each goes before it comes out on the other side. A place counts only when it is thin over a few mm², so the tip of a sharp corner, such as where two strokes of an engraved letter meet, is left out. Long sharp edges still count, such as a knife edge, a thread's crest or a narrow ridge between engraved letters, so list the parts to check rather than every one when a part has those. In a model's own tests, `built.walls(of: "cup", thinnerThan: 1.2)` from letCAD gives the same answer.

**Constants need no comment.** A number your code keeps in a `let`, such as `let side = 34.0` or `let ribs = 6`, is listed under **Constants**, after the sliders and below the requirements, with the type it is in and a label made from its name. It is read-only: click it to see its line in the code. Those directly in a type or in the file count, `static` ones too, not those inside a `body` or a function. A `let` marked `// requirement` is listed as a requirement only, and formulas such as `let inside = 40.0 - 2 * 3` are left out.

**Optionally, colours in the code.** A model written with letCAD gives a part's struct a `color`:

```swift
struct Lid: Solid {
    let color = "#e8994a"
    var body: some Solid { Box(60, 40, 3) }
}
```

The part it becomes is painted with it, and is that colour in `assembly.step` and the 3MF files. While it is a `"#rrggbb"` literal, clicking the swatch of the part's layer opens a colour picker that saves to this line (⌘Z undoes), and a new colour there repaints the model without compiling or building. It is a value like any other, so it can also follow a size or be given to one part only, `Lid(color: "#c8553d")`; those are changed in the code. A shape without a struct takes `.color("#5b8ec4")`, which the picker writes to as well when every part of the layer has it. What covers what is in [letCAD's reference](https://github.com/letCAD/letCAD/blob/main/docs/Reference.md).

A comment does it by part name, over the struct's own, and for models written without letCAD:

```swift
struct Lid {
    // color: lid, lid_*
    var color = "#e8994a"
}
```

That's `// color: <parts>`, the names separated by commas, followed by a `var` or `let` with a `"#rrggbb"` literal, read from the text. It colours the parts named (`*` matches anything). Without part names, or without the comment on a `color`, it colours the parts that have no other colour in the layer whose `code` in `code2cad.json` points at its struct.

A part gets the colour of a `// color:` that names it first, then letCAD's, then its colour in `code2cad.json`, then its layer's in the code, then in `code2cad.json`.

**Optionally a `code2cad.json`** next to `Package.swift`, for what isn't geometry. Every field can be left out:

```json
{
  "title": "My thing",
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

`clearance` sets how parts are checked against each other, see below. `layers` are for a model with a `build(draft:)`, or to put several parts of an assembly in one: without them each part of an assembly has its own. `anchors` are for a model with a `build(draft:)` too. `groups` orders the sliders, `anchors` lists, per axis, model properties that are positions, so the pink marks can tell a part that only moved along with one from a part that changed shape, `parts` sets the exploded-view offset and colour of matching parts (`*` matches anything, the first match wins).

### Clearance and clashes

`letcad build` measures every pair of parts: each part you make against the others and against the ones shown for reference. A pair that overlaps fails the build, `letcad build` exits with 1, so CI catches it.

Measuring the exact shapes can take minutes when a model has threads or springs, so while you work in the viewer the same pairs are checked on the meshes instead, in a moment. That quick check is right to a few hundredths of a millimetre and says how deep two parts go into each other. Parts that go in by less than 0.15 mm are listed as touching, since a mesh can't tell those apart. **Check**, in the **Fit** list, measures the exact shapes of the model shown and its requirements, and exporting everything always does.

In the viewer an overlap is marked in red where it's deepest, and after Check as the shared volume, through the parts in front. Parts nearer than the gap you keep (0.2 mm by default, set in the **Fit** list) get orange dots on their nearest points, with a line between them. Click a line of the list to look at it. Drafts and focused builds aren't checked.

In `code2cad.json`, `clearance` takes:

- `gap`: the gap in mm to keep, the default for the panel's setting. Pairs up to the larger of it and 1 mm are measured, so the panel can go that high without building again.
- `strict`: `true` fails the build on a gap below `gap` too, or on parts that touch, not only on overlaps. Without it they are listed by `letcad build` as `close:` lines.
- `touching`: pairs meant to touch or sit close, such as a lid on its box, shown in grey. `"lid / body"` is that pair either way round, a single name every pair it's in, `*` matches anything.
- `pressed`: pairs meant to overlap a little, such as ribs that grip a hole or a barb that snaps under a rim. Their overlap is drawn and listed in grey, and doesn't fail the build.
- `skip`: pairs or parts never measured, such as a thread that is meant to bite.
- `references`: `true` also measures reference parts against each other.

The pairs in `Assembly.clashes` are still checked for overlap when they aren't already, such as two reference parts.

In a model's own tests, `built.fits(within: 0.2)` from letCAD gives the same list: `#expect(built.fits(within: 0.2).filter { $0.kind == .overlap }.isEmpty)`.

### Several models in one package

A package can hold a library of parts: a folder and a target for each, with one solid or one assembly in it.

```swift
let parts = ["Lid", "Hook"]  // Sources/Lid, Sources/Hook
targets: parts.map { .target(name: $0, dependencies: [.product(name: "LetCAD", package: "letCAD")]) }
```

`letcad Sources/Hook` opens the hook, and what it exports goes in `Sources/Hook/out`. A `code2cad.json` in a part's folder is optional there too. A package with only one such part keeps its `out/` beside `Package.swift`, and so does one with a `code2cad.json` there, which stays one model.

Models with a `build(draft:)` can share a package too. Each needs its own `code2cad.json` in its folder, `{}` is enough, and what they share goes in a library target:

```swift
targets: [
    .target(name: "Shared", dependencies: [occt], path: "shared"),
    .executableTarget(name: "Lid", dependencies: ["Shared", occt], path: "lid", exclude: ["code2cad.json", "out"]),
    .executableTarget(name: "Base", dependencies: ["Shared", occt], path: "base", exclude: ["code2cad.json", "out"]),
]
```

`letcad` in `lid/` opens the lid, `letcad base` from the package opens the base. `letcad` in the package, or in any folder above it, opens the model used last there. The folder icon above the viewer's left panel shows a file tree of the package: a model's own file opens in the code pane, any other code file (a shared library, `Package.swift`) opens read-only, and a file or folder of another model switches to that model in the same tab. The arrow beside a folder folds or unfolds it, which the browser remembers; at first only the open model is unfolded. The model's folder has its `out/`, and the paths its code reads start there. All the models compile in one generated package, so OpenCascade compiles once, and two can be open at once on different ports. What the library exports must be `public`. The viewer only watches the model's own folder, so after changing a library, save one of the model's files to recompile.

[`Geometry.swift`](Geometry.swift) has helpers worth copying when you write with Kernel directly. A project that imports OCCTSwift, as it could before, is asked to import `Kernel` instead: what it has goes by the same names. OpenCascade can report success after a cut or join that did nothing, so its `cut` and `join` check the volume, `round` and `fillet` fall back to smaller radii, and `tube` sweeps a round wire along points.

## Tests

How far does a part give when something presses or pinches it, and does it reach what is inside? Right-click a part and choose "Test how far it bends", or open Tests: the flask in the left panel.

A new test asks for the part and what happens to it, then only for what that needs. Once it can run it is one line, such as "Cup, pinched at 100 N": click it to change it. What has a default is under **Options**, whose line says what you changed there.

- **What happens to it:** "Pinch" takes one click and finds the other side by itself, "Push a spot" is one round spot, "Push a face" a whole face. Each has its force in newtons. Options can add more of them.
- **Made of:** the part's material, see below. It is asked for only when the code doesn't say.
- **Held still:** the face that can't move, asked for after a push. A pinch needs none, its two sides hold the part.
- **Held up by**, in Options: the other parts it bends into. Studio finds them when the test runs, and asks what one is made of if that isn't said. Each is loose, so it only pushes back where they touch; "Glued" holds on to it, and "Left out" ignores it. "+ Glued part" adds one yourself.
- **Passes when**, in Options: nothing moves further than you allow, or the part doesn't reach another one, such as one inside it.

Run draws the part bent and coloured by how far it moves, or by its stress, with a white dot on the worst place. The slider goes from the part before the load to its full bend, with the real millimetres beside it. The bend is drawn at its real size; 2×, 4× and 8× enlarge it to show where the part gives.

The first answer comes from a coarse mesh, in seconds. Studio then makes the mesh finer only where the stress changes sharply, and runs again until the answer hardly moves: "Settled within 3%". The result is updated on the way, and "Stop here" keeps the answer there is. After about three minutes, or when a closer answer needs more memory than the Mac has free, it stops by itself and says that it hasn't settled. In a sharp inside corner the stress never settles. The result says so: round that corner to see what the part really takes.

After a size change the test is marked as old: run it again and the last figure is shown beside the new one.

With parts that hold it up, the result gives for each the force it takes, how much it is squashed and its highest stress, and draws them bent too. These tests take longer, often a minute, as Studio has to find where the parts touch. A part with nothing behind it is only pushed away: it is left out, and the result says so.

**What parts are made of** is in the code, beside the colour:

```swift
struct Lid: Solid {
    let color = "#e8994a"
    let material = Material.petg
    var body: some Solid { Box(60, 40, 3) }
}
```

Right-click the part, choose it at "Made of", and Studio writes that line, or changes the one that is there (⌘Z undoes). "Other…" is for a stiffness of your own, `Material.custom(stiffness: 2000)`, in MPa. It is optional, and only tests use it. For a shape without a struct, or something bought, write `.material(.petg)` after it in the code; after that the menu can change it. What is ready is in [letCAD's reference](https://github.com/letCAD/letCAD/blob/main/docs/Reference.md).

The tests are kept in `simulation.json` next to `code2cad.json`, so they go into git. So is the material of a part whose code has no place for it, such as one from a model written without letCAD. A place is kept as where it is and which way it faces, because the faces' numbers change with the sizes. If it can't be found again, Studio asks you to click it again rather than guess.

Each test takes parts as solid and even in all directions, with small bends, and as sliding past each other without friction unless they are glued: good for comparing sizes, rough for the force that breaks it. A printed part is weaker across its layers. Screws and sudden knocks aren't in it. Something made of several materials, such as a battery, is taken as one even block, so its stiffness is an estimate.

A part with many small roundings can need more pieces than your computer has memory for. Studio then uses fewer along the roundings, and if that isn't enough, coarser ones everywhere, which the result says.

Running one needs two free programs, [Gmsh](https://gmsh.info) for the mesh and [CalculiX](https://www.calculix.de) to solve it. Studio starts them and reads their files; it contains nothing of them, and everything else works without them. The first time you press Run without them, Studio asks to install them and then runs the test. To do it yourself:

```bash
make simulation-tools
```

Both go in `~/Library/Application Support/code2CAD/tools`, about 160 MB, or on Linux in `~/.local/share/code2CAD/tools`, about 400 MB, or in the folder `CODE2CAD_TOOLS` says; delete the folder to remove them. Gmsh is its makers' package on PyPI, CalculiX comes from conda-forge. Ones you already have are found on the `PATH`, in Homebrew's folder, or where `CODE2CAD_GMSH` and `CODE2CAD_CCX` say.

## Ask

The sparkle icon in the browser viewer, also in the Mac app, takes a part or a change in your own words, such as "a key cover for a 26 mm key" or "make the walls thicker", and an AI model writes the letCAD code. In a new project the part takes the place of the box it starts with; otherwise your parts stay.

Choose xAI, OpenAI, Anthropic, Google Gemini or OpenRouter and paste your own API key. "Another address" takes any service with OpenAI's chat completions, also one on your computer such as Ollama. The model's name can be changed, as providers replace them often.

- **What is sent:** your words, the model's Swift files, letCAD's reference and a few examples go to that provider, which charges your key. Nothing is sent before you press Ask.
- **Quick, Careful or Thorough** is how long the model thinks before it writes. Quick is enough for most parts. The others take longer and cost more, for shapes that are hard to work out. The code appears beside your files as it is written, and Stop ends it. Studio stops one that takes over 3, 6 or 15 minutes.
- **The key** is kept in the macOS Keychain, not in the project or the page. On Linux it is in a file only you can read, `~/.local/share/code2CAD/keys.json`. Other programs you run can get it too, so give it a spending limit.
- **Before you see it as done**, Studio compiles the code without running it, and sends what is wrong back, up to 3 tries in all. After that it says what still fails, and the code can't be used.
- **You see the part first.** Once the code compiles, the part takes the place of your model on screen, with what the build finds. Show mine goes back to your model, and Preview shows the part again. Studio builds it in a copy of the project in `.build`.
- **Nothing is written in your files until you press Use this code.** The suggested code is shown next to your files. ⌘Z takes it all out again.
- **The code runs on your computer to show the part**, before you have read it, as a model is a Swift program. Code that reaches for files, the network or other programs is refused first, but that is a filter and not a sandbox, so choose a provider you trust.
- If the build then finds something, such as a rounding that doesn't fit, "Ask to fix it" sends that back.

## letCAD: the model written like SwiftUI

[letCAD](https://github.com/letCAD/letCAD) is a small declarative layer over Open CASCADE, in its own repository, with everything it can do in its [reference](https://github.com/letCAD/letCAD/blob/main/docs/Reference.md). Solids are structs with a `body`, and they stack the way views do:

```swift
import LetCAD

struct Battery: Solid {
    var body: some Solid {
        Stack(.up) {
            Cylinder(d: 34, h: 59)
            Cylinder(d: 8, h: 2)  // starts where the first one ends
        }
    }
}
```

`Parts`, from the same package, has standard screws, nuts, inserts, holes, bearings, extrusion and connectors with their real sizes. A slider can choose the size: `var size = 3  // 3, 4, 5`, then `Metric(size)`.

A project depends on it with `.package(url: "https://github.com/letCAD/letCAD.git", from: "0.5.0")` and `.product(name: "LetCAD", package: "letCAD")`. `letcad` compiles the model with the letCAD version in this repository's `Package.swift`, whatever the project's own says. Another version goes in both `Package.swift` and `Sources/StudioCore/Building/Harness.swift`. To change letCAD and see it in the viewer, set `LETCAD_HOME` to your checkout of it, in a folder called `letCAD`, for both `swift build` and `letcad`.

In a model with a `build(draft:)` of its own, `build()` gives the parts by name, ready for its `Assembly`:

```swift
let built = Group {
    cup.part("cup")
    enclosure.battery.ghost("battery")
}.build()
a.parts = built.printed
a.references = built.ghosts
a.notes += built.issues
```

### The steps of a part

The arrow beside a part in the list of parts folds out its steps: what its code does, in the order of the code, such as a box, a rounding, then a cut. Point at a step to mark its code, click it to go there. Steps in braces, or in a property such as `foot`, open under the step that uses them, and an `if` or a loop is one step. Clicking a surface of the model opens its part and marks the step that made it. One part is open at a time. The list only reads the code, and follows it as you type.

**Step back in time.** Clicking a step also shows the part as it was right after it, before the steps that follow, which go dim. A bar under the model says where you are, *After Round, step 2 of 5*, and **Back to now**, Escape or a click on the last step brings the whole part back. Your code isn't changed. When a step can't be made, such as a rounding that is too big, the bar says which one it was. Sliders still work meanwhile, and so do measuring and cutting the view; any other change to the code brings you back to now. The first time takes a few seconds more, as a copy of the model is compiled with all its steps, which starts when you fold them out. After that a step takes well under a second in most models. A step inside another one, in a loop or in a condition only shows its code. So do the steps of a `body` with a `guard`, a function or a type in it, or a `return` inside an `if`.

**Add a step in between.** While you are stepped back, **Chamfer**, **Round**, **Hollow** and **Hole** work on the part as you see it, and write their call right after that step instead of at the end. So you can round an edge before the part is hollowed. The new step is shown, with the later ones still after it, and ⌘Z takes it out. When a later step can't be made any more, the bar says so. **Sketch**, **Push and pull** and **Move** work on the whole part only.

**Switch a step off.** Point at a step and click its eye to see the part without it, to compare the two or to find out what a line does. Several can be off at once, also while you are stepped back. The bar says what is missing, and **Show all** or Escape brings it back. Your code isn't changed, sliders still work, and if another step can't be made without the one that is off, the bar says which. The first shape of a solid has no eye, nor do a sketch's steps, since there is no solid without them, nor a colour, a material or a name. The shape tools wait meanwhile, as they write for the part as its code makes it. The eyes work on one part at a time.

**Keep in the code** makes comments of the steps that are off, `/* off: .fillet(3) */`, and ⌘Z puts them back. They stay in the list, dimmed, so a click on the eye shows the part with one of them again, and **Keep in the code** then makes it code again. A step with a `/* */` comment in it can't be kept off this way, comment it out yourself.

**Move a step.** Drag a step up or down in the list to see the part with it in another place, such as a rounding before the part is hollowed instead of after. ⌥↑ and ⌥↓ do the same for the step that has the focus. In the Mac app a right-click on the step has **Try It Earlier** and **Try It Later** instead. Your code isn't changed yet: the bar says where the step would go, and what goes wrong when it does, such as another step that can't be made any more. **Apply** moves it in the code, with ⌘Z to put it back, and **Cancel** or Escape leaves everything as it was. The first look at a new order takes a few seconds, as the steps are compiled that way. A step stays in its own solid, and what is still flat stays before the step that makes it a solid. The first shape of a solid and an `if` or a loop can't be moved, nor can steps in braces.

**Remove a step.** Point at a step and click its bin to take it out of the code. ⌘Z brings it back.

A step on lines of its own takes along the comment at its end, and the comment lines right above it. The rest of your code stays as it is written. When a comment is in the way, such as one over several lines, the viewer says so and changes nothing.

### Picking edges in the viewer

Writing an edge rule by hand is fiddly, so let the viewer write it. Put the caret in a `.fillet(…)` or `.chamfer(…)` call, then ⌥-click (Option-click) the model: on an edge, that edge; inside a face, the edges round it. ⇧⌥-click adds more to the same rule. The call's `edges:` is replaced with the shortest rule that takes exactly those edges, and they're drawn in orange on the model; ⌘S saves it. With the caret anywhere else nothing is written.

The edges are found where the call is, before the steps after it, and the rule is made of words about what they are: the sides of the solid at that step (`.top`, `.front`…), `.vertical`, `.horizontal`, `.circles`, `.new`, the solids you tagged (`.of("hole")`), combined with `.and`, `.excluding` and `.at(side)`. So it keeps taking the same edges when a slider changes the sizes. Tag the tools you cut and add, like `Cylinder(d: 3, h: 20).tagged("screw")`, and picks round them come out as `.of("screw")`. When no rule fits, it falls back to `.within(x:y:z:)` around where the edges are now, and says so, since that won't follow the sizes. It needs a model written with letCAD, and builds the clicked part up to that call, so it takes a moment.

### 2D sketches

When a model has a flat shape, a **Sketch** button appears above the view cube. It shows the sketch flat in place of the model, beside the code. An `Outline { … }` drawn by rules has every line and arc with its name and size, and the list of rules. It follows sliders and numbers in the code as you type; a new line or rule shows once you save and it has compiled.

- **Blue** sides are fully decided. **Orange** ones are still free, and the list says what: a length, a radius, a direction.
- A rule that can't hold with the others is **red**, with the sides it is about. The sketch is still drawn as far as the solver got, also when no model can be made from it.
- The mirrored half of an `Outline(mirroredAcross:)` is dashed.

Point at a side or a rule to find it in the drawing, and click a side to see where it is made in the code. A model with several sketches has a menu to choose one: those with rules first, then the other outlines, rectangles, circles, slots and arches in its code. It is the sketch as written, before a `fillet`, a cut or a move changes it.

**Drawn from point to point.** An `Outline(corners: […])`, `Outline([…])` or `Outline(from: …)` lists its points as the code has them. Click one, there or in the drawing, and change its x, y or radius where the code has a plain number, in blue: Enter or Tab writes it, and ⌘Z takes it back. What is worked out, such as `-94.5 + round` or `at(0, 0)`, is shown in grey and is changed in the code.

**From the list of parts.** Click a step that is still flat to see it as a 2D sketch, with its code marked: an `Outline`, a `Rectangle`, `Circle`, `Slot`, `Arch` or `Text`, also inside the braces of a cut, or a name that stands for one, such as `halfSection`. After a `.fillet(3)`, `.subtracting { … }`, `.offset(by: 1)` or `.at(x: 5)` it is the sketch as it is then, with its holes. The list stays beside it, so you can go from one step to the next. **3D model** or Escape goes back to the model as it was, and a click on a step that makes a solid shows that one.

One drawn without rules says so, and shows the length of each line and the radius or diameter of each arc and circle. It follows the sliders; another change in the code shows once you save. One that is made in a loop, and is another each time, has a menu to go through them. The first one you open takes a few seconds, while the steps are compiled.

### Instant preview

When the model is written with letCAD (a `Solid` or an `Assembly`, or a `Model` with a `var body: some Solid` or a `func body(...)` whose arguments all have defaults), the viewer shows each slider position at once, before OpenCascade builds anything. The runner describes the tree as signed distance functions, which takes about a millisecond, and the viewer raymarches it on the GPU (WebGL2 in the browser, Metal in the Mac app) until the draft's meshes arrive. StudioCore's `PreviewShader` turns the tree into the shader's distance functions for both. A dashed **Instant preview** badge says it's on screen; its tooltip lists what it shows differently. Turn it off with *Instant preview of sizes and numbers*. When a part is isolated and the `body` takes `only:` (like `func body(only: Set<String>? = nil)`), the preview describes just the shown parts too, so a big model previews as fast as the part you're working on.

In the browser, the parts that change keep a faint outline of how they were, and the overall size and the volume are shown before and after: of the parts you see, without the reference ones. The new volume has a ≈ until the model is built, then the measured one stays for a few seconds. The outline starts again with the next change.

Numbers in the code get the same preview as sliders. Change `.fillet(3)` to `.fillet(4)` and the model follows as you type, before you save, and after a save from any editor while the code compiles. For this the viewer compiles a second copy of the model, after the first and in the background, where every number in the code is asked for by its place, so the running program can be told the new ones: a number is followed through formulas, loops and other parts. It works when only numbers changed since that copy was made. Anything else, such as another modifier or part, waits for the compile as before, and so do numbers the program makes only once (a `static let`, or a `let` outside a type), `case` patterns, a decimal typed where the code needs a whole number, and the package's other targets, which models share.

That second copy builds the exact model too. When a save changes only numbers, a constant such as `let wall = 2` or a number inside a `body`, the draft starts at once, as for a slider, and the code compiles in the background to check it. A `static let` and a `let` outside a type work here too, though not in the instant preview. Until that compile is done, ⌥-clicking an edge asks you to wait. A model that isn't written with letCAD has no second copy, so its constants wait for the compile.

**A draft builds only the parts that changed** when the others would take long. The instant preview tells which parts are the same as in the model shown, or only somewhere else, and their meshes are taken from it. The exact model never is: its program goes on from the draft and makes every part for it, so a difference the preview can't show is there a moment later at most.

**What each number changes** is found by building a draft with it a little larger, several numbers at once, and comparing the surfaces. Of a letCAD model only the parts whose tree is different are built, and a part that is only somewhere else has its mesh moved. What is found stays in the project's `.build/changes-…` folder, up to 50 MB, so it is there at once when the project is opened again or a number is put back.

- **Exact**: the building blocks, `Extruded` with its twist and scale, `extrude(on:)`, `Revolved`, lettering, `Stack`, placing, mirroring, the booleans, `cut(on:)` profiles, what is cut into or raised from a flat face with `onFace:` (sloped or not), `extruded(upTo:)` when it ends on one flat face above the whole sketch, and rounding `.all`, `.vertical`, `.top`, `.bottom` or `.horizontal` edges of a box or a cylinder.
- **Close**: curves of an `Outline` or an `Arch` are drawn as short lines, a `Loft` goes straight from outline to outline, without the ones and the points that change it less than 0.02 mm, a `Cable` has tight corners; `hollow` on anything but a single block; a rounding that is too big is clamped rather than retried smaller.
- **Not drawn**: threads; drafts, several radii in one step, and roundings and chamfers of other edges than all, `.vertical`, `.top`, `.bottom` or `.horizontal` of a box or a cylinder, show sharp or upright; an `onFace:` step is left out, with a note, when the preview can't tell which face it is: after a step it doesn't show exactly (a chamfer, a draft, a thread…), on a `Cable`, a `Swept` or an `Imported` part, or when two faces are equally large; `Swept`, `Imported`, a `Loft` through sketches and an `extruded(upTo:)` that ends on a curved face or on several keep their mesh from the last build; `.applying` steps are skipped, and a part containing a raw `Shape` from Kernel keeps its mesh from the last build. Edges are outlined where two faces meet at an angle, but not where a fillet starts. On a high-resolution screen the preview draws fewer pixels while it can't keep up.

`Examples/cube` is the smallest model, a cube with rounded edges: start there. `Examples/cube-in-box` puts one in a container that fits whatever is in it, `Container { Cube() }`. `Examples/battery-case` is a round case for a D cell: each part is a `Solid` with its own sizes and a `var body`, and `Assembly.swift` holds the sizes the parts agree on, hands them out and puts the parts in place, so any part also builds on its own. Its `Requirements.swift` asks for a thinnest wall and room around the cell: drag *Lip wall* below 1 mm or above 1.4 mm to see one fail. `Examples/pen-cup` is a twisted cup made from one sketch. `Examples/wrench` is drawn flat first, by joining, rounding, growing and cutting sketches, then made thick both ways from the middle. `Examples/phone-stand` draws a shelf on a sloped face and ends its posts where they meet the back. `Examples/plug` and `Examples/cam-cover` are covers for flat-pack furniture, a push-in plug for a screw hole and a snap-in cover for a cam lock. `Examples/key-cover` holds the head of a key under a lid: it rounds the disc before cutting the pocket and the slot, so their edges stay sharp. `Examples/screw-mount` holds a screw level above a surface: one end is a round `Arch`, and the pockets for the nut and the washer start below the surface. `Examples/syringe-holders` is one holder in three sizes: two of them are the first with other numbers, `SyringeHolder(bore: 20, …)`, and `Holders.swift` shows them side by side. `Examples/toy-brick` clicks onto the common toy bricks, with as many studs as you slide to. `Examples/gridfinity-bin` stands on Gridfinity baseplates and stacks, with sliders for its cells and compartments. `Examples/bearing-block` holds a shaft in a bearing from Parts, and picks the bearing from the shaft's diameter. `Examples/gear` is a straight or helical gear with involute teeth: two with the same module and opposite helix angles run together. `Examples/surf-fin` lofts a blade through 14 foils, from a flat inside to the same curve on both sides, on a tab for Futures fin boxes, 17.7 mm deep for side fins or 12.7 mm for centre and rear quad ones; try a printed tab in your box first. `Examples/air-duct-adapter` joins a round duct to a rectangular opening, with a loft through nine outlines, from a rectangle with round corners to a circle, that runs into the round end without an edge. `Examples/planetary-gearbox` is a larger assembly: a sun gear, three planets on bearings, their carrier, and a case with a toothed ring, held by screws. The gears are always turned so their teeth mesh. Slide *Turn the input* to see them roll, with a flat cut through the middle, and *Explode* to take it apart. `Examples/robot-gripper` has the most parts: one MG90S servo closes two fingers through a pair of gears, and a second arm beside each keeps them parallel. Slide *Between the pads* to open and close it: the code works out the arms' angle, and the thickest bar that fits the grooves in the soft pads. It bolts to a robot arm with four M6 screws on a 50 mm circle. Servos differ, so measure yours and its horn first: `Linkage.swift` says which one it is, and its sizes come from Parts. `Examples/drone-frame` is the frame of a quadcopter: four arms clamped between carbon plates, sized by its propellers. Slide *Propeller* from 4 to 7 inches and the arms and plates follow, so the blades stay clear. Its sizes are typical ones, not a kit's: measure your motors and electronics first. Three are sketches drawn by rules, which a solver turns into points: `Examples/link-arm` is two round ends and the lines that touch both, `Examples/pipe-clip` draws half and mirrors it, with a bend placed by the sides it meets, and `Examples/gusset` has equations between its sides, and a height no rule gives. See them flat with the **Sketch** button, above the view cube. `Examples/bottle` shows most of the DSL in one model: a revolved bottle with a threaded neck, and a knurled cap with the matching groove, a chamfered lead-in, engraved lettering and a swept loop: `letcad Examples/bottle`.

<img src="examples/gear.png" width="49%" alt="The gear example in the viewer, with sliders for its teeth, width, helix, bore and play"> <img src="examples/surf-fin.png" width="49%" alt="The surf fin example in the viewer, with sliders for its height, base, sweep, thickness and cant"> <img src="examples/air-duct-adapter.png" width="49%" alt="The air duct adapter example in the viewer, with sliders for its funnel, round end and wall"> <img src="examples/planetary-gearbox.png" width="49%" alt="The planetary gearbox example in the viewer, taken apart"> <img src="examples/robot-gripper.png" width="49%" alt="The robot gripper example in the viewer, holding a round bar">

## How it works

To change Studio itself, see [where the code is](Code.md).

<a href="what-happens.html"><img src="what-happens.png" alt="What happens in letCAD Studio: moving a slider or changing a number in the code starts the instant preview, the draft and the exact model at once while the code compiles in the background; any other change waits for the compile. Then the steps of the preview, the model, the compile and the pink areas that show what a size changes"></a>

`letcad` writes a small package in your project's `.build/code2cad-harness`. It compiles your files (except `main.swift`) together with a generated runner that reads the marked sizes, so your types don't need to be `public` and your package never imports code2CAD.

OpenCascade, letCAD and the viewer are compiled once for all projects, into one library in Studio's own `.build` folder, by `make install` (`letcad prepare` does it by hand). So a project compiles in seconds. What Swift keeps of their modules is there too, in `.build/project-modules`, so a project's own `.build` starts at a few MB. After a change of Studio, or of Swift, the next project opened compiles the library again, which takes a few minutes. Projects opened with a Studio from before this keep OpenCascade in their `.build/code2cad-harness`, which can be deleted.

A project is only compiled when something in it changed. Opened again as it was, it shows its last model without the compiler. When its code changed while it was closed, the last model is there to look at while the new code compiles, and a mistake in it is shown on the page. After a change of Studio or letCAD the first opening waits for the compile. What a viewer kept for a port is removed when the project is opened on another one, unless that viewer is still open. It is safe to delete a project's `.build` folder: the next opening makes it again.

The examples come compiled: `make install` downloads one program that has them all, and OpenCascade once, with their shapes and pictures, about 35 MB (`letcad fetch-examples` does it by hand). GitHub makes it for each version of `main`. `make publish-examples` does the same from a computer, for its own system, and has to be run again after a change of Studio, letCAD or an example. While the Studio repository is private, the download needs the [GitHub command line](https://cli.github.com), signed in with access to it. Sliders and numbers in the code work with it at once. What each variable and constant changes comes with it too, for the example as it is: with another number, the viewer finds it again as for any project. Meanwhile the example's own program is compiled behind it, and takes over for any other change of the code. An example whose code was changed in more than numbers, or one without a download for this version of Studio, such as a changed one, is compiled first as any project is. The downloads are in `code2CAD/examples` in `~/Library/Application Support`, or `~/.local/share` on Linux.

The viewer's own logic, what the browser page and the Mac app show beside the model, is plain Swift in `StudioCore`'s `Viewer` folder, with tests: which sizes a layer's code reads, which colour mark paints each part, where each size's number is in the code and what the last commit had, the fit list, where an ⌥-clicked edge rule goes, completion, the wording of requirements, which surfaces a size changes, and the instant preview's distance functions (GLSL for the page, Metal for the app). The page asks the server for it (`/view`, `/fits`, `/complete`, `/rule/call`, `/rule/edit`, `/nudge`), and the Mac app calls it directly, so both are thin skins over the same engine.

## Why it suits AI assistants

**Made for working with AI.** A model is text, so an AI assistant can read it, change it, build it and run its tests, the same way it works on any other code. letCAD makes that work cheaper and more reliable:

- **Fewer tokens.** A box with a lid takes 30 lines and about 1,440 characters written with Kernel alone, and 23 lines and 700 characters in letCAD: half the size, and every line says what it means instead of spelling out corner coordinates. Shorter code is cheaper to read and edit, and more of a model fits in the assistant's context. [`SameBoxTests`](https://github.com/letCAD/letCAD/blob/main/Tests/LetCADTests/SameBoxTests.swift) builds both and checks they give the same solids.
- **Intent you can read.** letCAD is declarative: the code says what the part is, a box with rounded vertical edges and a plug stacked under the lid. Plain Kernel is imperative: make this box at these coordinates, filter edges by position, fillet them, cut. An assistant, or a reviewer, sees what a change means without replaying the steps.
- **Less geometry in its head.** Assistants are weak at mental geometry: corner coordinates, tangent points, which edge is the top one. With letCAD the code states the intent, `Stack(.down)`, `.fillet(3, edges: .vertical)`, `.cut(on: .front)`, and the library works out where things are.
- **It can check its own work.** Volume tests, `gap` and `clashes`, and the watertight-solid checks of `letcad build` let an assistant prove a change did what it meant, and CI catches it when it didn't.
- **A language it knows.** Swift and SwiftUI-style builders are all over the code it learned from, so it writes them fluently.
