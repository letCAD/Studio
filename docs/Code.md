# Where the code is

Back to the [guide](Guide.md). This is for who wants to change letCAD Studio itself.

Studio is a server written in Swift and a page in the browser. The page asks the server for the model, draws it, and sends back what you change. The server writes it in your Swift files and builds them.

## The page

It is in `Sources/Code2CAD/viewer`: plain JavaScript modules, served as they are, without a framework or a build. There is a folder for each area, so a feature's files are where its name says.

| Folder | What is in it | Start reading at |
| --- | --- | --- |
| `view/` | The scene and its camera, clicks and keys, the list of parts, the cut, measuring, the exploded view | `scene.js` |
| `model/` | Sizes, constants, requirements, colours, the file tree, opening another model | `sizes.js` |
| `code/` | The code beside the model: its colours, typing in it, its numbers | `code-pane.js` |
| `editing/` | What changes the code from the model: chamfers, holes, sketches, push and pull, moving, copying, renaming, undo | `write-shape.js` |
| `instant-preview/` | The instant preview, the flat sketch, the size labels and what a size changes | `show-preview.js` |
| `building/` | Asking the server what is new, progress, how parts fit, export | `follow.js` |
| `asking/` | Describing a part in words, and the code that comes back | `ask.js` |
| `testing/` | How far a part bends | `test.js` |
| `vendor/` | three.js, as it is published | |

These files are outside the folders:

- `viewer.js` starts the page.
- `page.js` is what the page knows: the model on screen, what is selected, what is being changed. Something that more than one file changes is there, as `page.selected`. What only one file changes stays in that file.
- `tools.js` makes the tools (the chamfer, the hole, the ruler…) and tells each what it needs to know of the page. Their order counts: the first one gets a key or a click first.
- `helpers.js` has the few small functions used everywhere.
- `open.html` and `open.js` are the start page, where a model is chosen. `tree.js`, the tree of folders, is for both pages.

The addresses `/preview/` and `/out/` are the server's, for models it built, so the page can't have folders of those names. That is why the preview's folder is called `instant-preview/`.

To add something, put it in the file of its area, or in a new file there with a first line that says what it does. A tool is a function that is given what it needs and returns what can be done with it; make it in `tools.js`.

## Words

One word for each thing, in the page and in the code.

| Word | What it means |
| --- | --- |
| Model | What is open: a folder with Swift files that make parts |
| Part | One solid of the model, with a name. `pieces` are the parts as they are drawn |
| Layer | A row in the list of parts: one part, or several that belong together |
| Size | A number of the code with a slider, a `var` |
| Constant | A number of the code without one, a `let` |
| Requirement | What the design must meet, such as a thinnest wall |
| Preview | The model drawn at once on the graphics card, before it is built. The server calls it `/sketch` |
| Draft, exact | The two builds: a quick one to look at, then the one that is checked and exported |
| Sketch | A flat drawing that is made thick |
| Edit | A change to the Swift files, one step of undo |
| Fit | How much room there is between two parts |
| Test | Pressing or pinching a part to see how far it bends |

## Checking a change

The page needs nothing installed. To check or format its code, with [Node](https://nodejs.org):

```sh
npm ci           # once
npm run check    # formatting, and types
npm run format
```

The types are in comments, `/** @type {string | undefined} */`, and TypeScript only reads them. `types.d.ts` has what the browser's own types are too strict about. GitHub runs the same check on each pull request.

The Swift code has `swift build` and `swift test`.
