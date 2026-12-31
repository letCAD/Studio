// What the page knows of the open model and of what is being done to it: everything that more than one file changes.
// What only one file changes stays in that file. Opening another model clears it, see forgetModel in model/open-model.js
import * as THREE from 'three';

export const nothingWorkedOut = () => ({
  reads: {},
  colors: { parts: {}, layers: {}, sizes: {} },
  places: {},
  templates: [],
  requirements: { summary: '', details: {} },
});

/**
 * @typedef {{ parts: Record<string, string>, labels: Record<string, string> }} NewNames old name: new name
 * @typedef {{ parts: string[], by: number[], since: string }} Move since: the report shown when it was written
 * @typedef {{ file: string, line: number, column: number, old: string, new: string }} NumberEdit a number in the code, lines from 0
 */

export const page = {
  // ---- the model on screen
  /** @type {any} the server's answer to /state that is shown */
  shown: {},
  /** @type {string | undefined} its report's id */
  shownId: undefined,
  /** @type {string | undefined} the id of the last report looked at, shown or not */
  lastSeen: undefined,
  /** @type {any[]} each part as it is drawn, see view/pieces.js */
  pieces: [],
  /** @type {any[]} layers from the model: label, color, printed, visible, file and find (where its code is), plus on and clear here */
  groups: [],
  codeBuilt: true, // it was built from the code as it is now
  bounds: new THREE.Box3(new THREE.Vector3(-25, -50, -30), new THREE.Vector3(25, 40, 30)),
  dirty: true, // something changed since the last frame
  /** @type {Move[]} parts moved in the code, and not built there yet */
  moves: [],
  /** @type {NewNames[]} the renames it was built before */
  newNames: [],
  /** @type {{ part: string, file: string } | undefined} one it is being built with, to select when it's there */
  added: undefined,
  taken: false, // what a language model suggested is in the code, whose build takes its place

  // ---- what of it is looked at
  /** @type {string | undefined} name of a part, so it survives a rebuild */
  selected: undefined,
  /** @type {{ layer?: string, part?: string } | undefined} by name so it survives a rebuild */
  isolated: undefined,
  /** @type {string | undefined} the part the menu is open for */
  menuPart: undefined,
  flipped: false, // the cut shows its other side
  homeView: new THREE.Vector3(1, -1.3, 0.8),
  cubeLabels: ['Right', 'Left', 'Top', 'Bottom', 'Front', 'Back'],
  /** @type {string | undefined} what the list of layers was made for */
  drawnLayers: undefined,
  /** @type {boolean | undefined} whether the parts for reference are listed, once that was chosen */
  unfolded: undefined,
  shapeTools: ['chamfer', 'fillet', 'hollow'], // those the running c2c can write

  // ---- sizes, and what they change
  edited: false, // changed here, and not built yet
  holding: false, // while a size's slider is held, the panel isn't rebuilt under it
  /** @type {string | undefined} everything about the sizes except their values */
  definitions: undefined,
  /** @type {Map<string, string>} type: the name of the template chosen last, to say what its sizes started from */
  templatesChosen: new Map(),
  allSizes: false, // all are listed, though a layer or part is isolated
  /** @type {string | undefined} the size whose changes are pointed at */
  pointedSize: undefined,
  /** @type {string | undefined} the size and model that the changed surfaces are for, or are being found for */
  changesFor: undefined,
  /** @type {object | undefined} the search for them that is under way */
  findingChanges: undefined,
  pointing: false, // changed surfaces are marked on the model
  /** @type {{ key: string, value: number } | undefined} a constant being pulled on the model, with its value now */
  pulled: undefined,

  // ---- the instant preview
  previewable: true, // false when the model isn't written with LetCAD, until the code changes
  previewing: false,
  previewAgain: false,
  previewAgainTyped: true,
  /** @type {Set<string>} the parts it draws, whose meshes are hidden meanwhile */
  previewed: new Set(),
  typedShown: false, // it has numbers typed and not saved, which no build has
  /** @type {(() => { file: string, text: string } | undefined) | undefined} while a number is open in the code: its file, with what it says now */
  trying: undefined,
  asksFlat: 0,
  previewTurn: 0,
  previewShown: 0,

  // ---- colours, fit and requirements
  /** @type {any[]} colours in the Swift files: { key, owner, file, line, column, value, parts }, read by the server without a build */
  codeColors: [],
  /** @type {{ old: string } | undefined} a colour picker is open, its colour is shown before it is saved */
  choosing: undefined,
  /** @type {any} what the page shows beside the model, worked out on the server in StudioCore, see loadWorkedOut */
  workedOut: nothingWorkedOut(),
  /** @type {any} the shown report's clearance: gap and reach in mm, fits, and the model's title */
  fit: undefined,
  /** @type {Map<string, THREE.BufferGeometry>} overlap STL file: geometry */
  fitShapes: new Map(),
  /** @type {any} which pairs to list and how: { gap, text, items: [{ index, key, kind, amount, title }] } */
  fitList: undefined,
  /** @type {string | undefined} the pair clicked in the list, "a / b" */
  pickedFit: undefined,
  /** @type {any[]} the shown report's requirements */
  requirements: [],
  /** @type {string | undefined} the key of the one clicked */
  pickedRequirement: undefined,

  // ---- the code
  /** @type {string | undefined} */
  codeVersion: undefined,
  /** @type {Map<string, string>} file name: its text, as it is saved */
  code: new Map(),
  /** @type {Map<string, any>} file name: lines added, changed and deleted since the last commit */
  gitLines: new Map(),
  /** @type {string | undefined} */
  shownFile: undefined,
  /** @type {string | undefined} text to look for, so it survives edits above it */
  shownLine: undefined,
  /** @type {[string, number] | undefined} that text and the line it was on, when several lines have it */
  shownNear: undefined,
  /** @type {[string, number] | null | undefined} the file and line number of a compile error */
  errorLine: undefined,
  editing: false, // a number of the code is open, so the lines aren't drawn again
  drawLater: false, // they are when it closes
  /** @type {string | undefined} the slider values the shown code was drawn with */
  drawnTrials: undefined,
  /** @type {number[] | null | undefined} the caret, kept when the text is set again */
  typingAt: null,
  hasTyped: false, // the textarea's own ⌘Z has typing to undo; otherwise ⌘Z steps through the saved changes
  saveFailed: false,
  /** @type {string | undefined} the name of the file a language model is writing */
  writing: undefined,

  // ---- changes to the code
  notice: '', // about the last edit, stays until the next one
  /** @type {Promise<any>} one at a time, even when the keys are pressed quickly */
  queue: Promise.resolve(),
  /** @type {{ undo: any[], redo: any[] }} survives a page refresh, but not closing the page */
  history: JSON.parse(sessionStorage.getItem('edits') ?? '{"undo":[],"redo":[]}'),

  // ---- building
  waiting: false, // a rebuild that could not reach the builder
  /** @type {any[]} the loader's steps */
  buildSteps: [],
  /** @type {any} the build under way or the last one; times are ms since 1970, the builder's own where it gave them */
  timed: undefined,

  // ---- the open project
  switching: false, // another model is being opened
  modelFolder: '',
  topFolder: '',
  topPath: '',
};
