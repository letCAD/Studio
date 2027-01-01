// Every tool of the page, told what it needs to know of it. Their order counts: the first one listens to the keys first
import * as THREE from 'three';
import { page } from './page.js';
import { $, forModel, inField, mmText, post } from './helpers.js';
import { asking as askPanel } from './asking/ask.js';
import { suggesting } from './asking/suggested.js';
import { lookAtSuggested, showProposed, showWriting, useAnswer } from './asking/suggestion.js';
import { closeTiming } from './building/timing.js';
import { madeBy } from './code/clicked.js';
import { showCode, showSizeCode } from './code/code-pane.js';
import { declaration } from './code/declaration.js';
import { editor, unsavedFiles } from './code/editor.js';
import { libraryCodeOf, showInside } from './code/library-code.js';
import { editPlace } from './code/number-field.js';
import { placeOf } from './code/numbers.js';
import {
  ahead,
  backToNow,
  stepMarks,
  stepOrder,
  steppedAt,
  stepsRead,
  stepTo,
  takeOut,
  tryMove,
  turnStep,
} from './code/step-back.js';
import { stepping } from './code/steps.js';
import { repeating } from './editing/copy.js';
import { picking } from './editing/edge-rule.js';
import { beveling } from './editing/edge-tools.js';
import { keepHistory, saveAll } from './editing/history.js';
import { holing } from './editing/hole.js';
import { moving } from './editing/move.js';
import { askToCopy, copyPart, movePart, renamePart, sayShortly } from './editing/parts.js';
import { pullConstant, pullSize, pullWritten, writtenNow } from './editing/pull-size.js';
import { pushing } from './editing/push-pull.js';
import { renaming } from './editing/rename.js';
import { drawing } from './editing/sketch.js';
import { holeLook, writeShape } from './editing/write-shape.js';
import { drawRequirements, lookAtRequirement, requirementRoot } from './model/requirements.js';
import { pickOnModel } from './model/pick-on-model.js';
import { currentSizes, inputs, layerOf } from './model/sizes.js';
import { comparing } from './instant-preview/before.js';
import { foundChanges, pointAt, shownModel, tryLarger } from './instant-preview/changes.js';
import {
  addRule,
  editFromSketch,
  lookFromSketch,
  readSketch,
  stepSketch,
  writeFromSketch,
} from './instant-preview/flat-sketch-edits.js';
import { drawnSketches } from './instant-preview/flat-sketch.js';
import { askFlatSketch } from './instant-preview/show-preview.js';
import { influence } from './instant-preview/size-labels.js';
import { testing } from './testing/test.js';
import { openTool } from './view/cut.js';
import { exploding } from './view/explode.js';
import { hitAt, hitOn } from './view/hit.js';
import { measuring } from './view/measure.js';
import { offerSide, showSide, toggleCode, toggleSide } from './view/panels.js';
import { arrange, followParts } from './view/pieces.js';
import { camera, controls, fitDistance, lookFrom, plane, redraw, renderer, scene, turnTo } from './view/scene.js';
import { isShown, isolate, select } from './view/selection.js';

// the constants and variables on the model, each where it changes it (see instant-preview/size-labels.js). It also says which surfaces
// each of them changes, for the faces that are pulled
const sizing = {
  camera,
  redraw,
  main: document.querySelector('main'),
  canvas: renderer.domElement,
  model: () => [
    ...(page.shown.report?.values ?? []).map(v => {
      const n = inputs.get(v.key)?.number.value ?? v.value;
      return {
        key: v.key,
        name: v.field,
        says: v.label,
        group: v.group,
        tint: layerOf(v.key)?.shown,
        advanced: v.advanced,
        built: v.toggle ? undefined : Number(v.value),
        value: v.toggle ? (Number(n) ? 'on' : 'off') : (v.names?.[n] ?? String(+Number(n).toFixed(3))),
      };
    }),
    ...(page.shown.report?.constants ?? []).map(c => ({
      key: c.key,
      name: c.field,
      group: c.group,
      built: c.value,
      value: String(+(page.pulled?.key === c.key ? page.pulled.value : writtenNow(c)).toFixed(6)),
      constant: c,
    })),
    // the requirements that drive the shape; the others are shown where they were measured, see drawRequirements
    ...page.requirements
      .filter(r => !r.check)
      .map(r => ({
        key: `need:${r.key}`,
        name: r.label,
        group: r.group,
        value: mmText(r.value),
        constant: { ...r, field: r.key },
        need: r,
      })),
  ],
  state: () => {
    const now = shownModel();
    return now && JSON.stringify(now);
  },
  // what one changes, kept with what the eyes in the panel found
  async find(key, next) {
    const now = shownModel(),
      id = now && JSON.stringify([key, ...now]);
    if (!id || foundChanges.has(id)) return foundChanges.get(id);
    const result = await tryLarger(
      key,
      next.filter(k => !foundChanges.has(JSON.stringify([k, ...now]))),
    );
    if (result) {
      foundChanges.set(id, result);
      if (foundChanges.size > 400) foundChanges.delete(foundChanges.keys().next().value);
    }
    return result;
  },
  busy: () => !!page.findingChanges || page.editing,
  root: part => page.pieces.find(p => p.name === part && (tester.shows(p.name) ?? isShown(p)))?.root,
  part: () => page.pieces.find(p => p.name === page.selected && isShown(p))?.name,
  size: () => page.bounds,
  built: () => page.pieces.length > 0,
  together: () => requirementRoot.visible,
  toggled: () => drawRequirements(),
  sees(point) {
    if ($('axis').value && plane.distanceToPoint(point) < 0) return false;
    const way = point.clone().sub(camera.position),
      far = way.length();
    const ray = new THREE.Raycaster(camera.position, way.normalize(), 0, far - 0.1);
    return !ray
      .intersectObjects(
        page.pieces.filter(p => p.group.clear < 0.3 && (tester.shows(p.name) ?? isShown(p))).map(p => p.solid),
        false,
      )
      .some(h => !$('axis').value || plane.distanceToPoint(h.point) >= 0);
  },
  point(key, left) {
    if (key || !left || page.pointedSize === left) pointAt(key);
  },
  pulls: key => {
    if (key.startsWith('need:')) return false;
    const i = inputs.get(key);
    return !i?.box && !i?.choices;
  },
  pull: item => (item.constant ? pullConstant(item.constant) : pullSize(item.key)),
  open(item, anchor) {
    if (item.need) return lookAtRequirement(item.need);
    const c = item.constant,
      place = c ? undefined : placeOf(item.key),
      file = c?.file ?? place?.file;
    const at = c
      ? page.code.has(file) && { file, ...declaration(page.code.get(file).split('\n'), c.line, c.field) }
      : place;
    if (!at || at.line === undefined) return;
    // an enum has names to pick from instead of a number to type
    if (!c && inputs.get(item.key)?.names) {
      showSizeCode(item.key);
      if (page.editing || unsavedFiles.size) return; // there is typed code to save first
      pickOnModel(item.key, anchor);
    } else
      editPlace({
        at,
        name: item.name,
        over: true,
        anchor,
        within: document.querySelector('main'),
        hold: on => {
          item.label.style.visibility = on ? 'hidden' : '';
        },
      });
  },
};
export const sizeLabels = influence(sizing);

// ⌥-click an edge or face: its edge rule, written in the rounding the caret is in (see editing/edge-rule.js)
export const edgeRule = picking({
  camera,
  renderer,
  redraw,
  post: (...a) => post(...a),
  sizes: () => currentSizes(),
  get editor() {
    return editor;
  },
  file: () => (page.code.has(page.shownFile) ? page.shownFile : undefined),
  at: name => steppedAt(name),
  text: file => unsavedFiles.get(file)?.text ?? page.code.get(file),
  saved: file => page.code.get(file),
});
addEventListener('keydown', e => {
  if (e.key === 'Escape') {
    if (!flatSketch.unpick() && !inField(e) && flatSketch.close()) return e.stopImmediatePropagation(); // one thing at a time
    edgeRule.clear();
    edgeRule.say('');
    clicked.clear();
  }
});

// a click on a surface: the line that made it and the sizes that shape it (see code/clicked.js)
export const clicked = madeBy({
  main: document.querySelector('main'),
  redraw,
  post: (...a) => post(...a),
  sizes: () => currentSizes(),
  at: name => steppedAt(name),
  names: () => sizeLabels,
  line: (file, n) => (unsavedFiles.has(file) ? undefined : page.code.get(file)?.split('\n')[n - 1]),
  inside: libraryCodeOf,
  openInside: part => showInside(part, true),
  open(file, n) {
    toggleCode(true);
    lookAtMade(file, n);
  },
  look: lookAtMade,
});
function lookAtMade(file, n) {
  const text = page.code.get(file)?.split('\n')[n - 1];
  if (text === undefined) return;
  showCode(file, text.trim(), n - 1);
  codeSteps.line(file, n, page.pieces.find(p => p.name === page.selected)?.group.label);
}

// chamfers, roundings and hollows made by clicking the model: the call is written in the code of the part, one step of the undo history
// (see editing/edge-tools.js). What they need to know of the page, the other shape tools do too
const shaping = {
  camera,
  renderer,
  redraw,
  post: (...a) => post(...a),
  sizes: () => currentSizes(),
  at: name => steppedAt(name),
  hit: e => hitAt(e),
  pieces: () => page.pieces.filter(p => tester.shows(p.name) ?? isShown(p)),
  owner: name =>
    [...(page.shown.report?.parts ?? []), ...(page.shown.report?.references ?? [])].find(p => p.name === name)?.owner,
  keepsEnter: e => inField(e) || e.target.closest('button, a, summary'), // else it applies what is picked
  twins: name => {
    const all = [...(page.shown.report?.parts ?? []), ...(page.shown.report?.references ?? [])],
      owner = all.find(p => p.name === name)?.owner;
    return all.filter(p => p.owner === owner).length;
  },
};
export const edgeTools = beveling({
  ...shaping,
  knows: tool => page.shapeTools.includes(tool),
  entered: () => {
    closeTiming();
    pushPull.stop();
    holeTool.stop();
    mover.stop();
    ruler.stop();
    repeater.close();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
    select();
  },
  apply: asked => writeShape('/bevel', asked),
});

// holes and cutouts placed on a surface, written the same way (see editing/hole.js)
export const holeTool = holing({
  ...shaping,
  knows: () => page.shapeTools.includes('hole'),
  side: edgeTools.side,
  face: edgeTools.face,
  ask: edgeTools.ask,
  entered: () => {
    closeTiming();
    pushPull.stop();
    edgeTools.stop();
    mover.stop();
    ruler.stop();
    repeater.close();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
    select();
  },
  look: owner => holeLook(owner),
  apply: (owner, asked) => writeShape('/hole', { owner, hole: asked }),
});

// a sketch drawn on a face and extruded, written the same way (see editing/sketch.js). It stops the other shape tools itself, and they stop it
export const sketchTool = drawing({
  ...shaping,
  controls,
  knows: () => page.shapeTools.includes('draw'),
  face: edgeTools.face,
  axes: holeTool.axes,
  entered: () => {
    closeTiming();
    ruler.stop();
    repeater.close();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
    clicked.clear();
    select();
  },
  look: owner => holeLook(owner),
  turnTo: (direction, box) => turnTo(direction, 1.1 * fitDistance(direction, box), box.getCenter(new THREE.Vector3())),
  apply: (owner, drawing) => writeShape('/draw', { owner, drawing }),
});

// faces pulled out or pushed in: a number of the code follows, or the face goes alone, written the same way (see editing/push-pull.js)
export const pushPull = pushing({
  ...shaping,
  controls,
  scene,
  knows: () => page.shapeTools.includes('pull'),
  sizing,
  face: edgeTools.face,
  axes: holeTool.axes,
  entered() {
    closeTiming();
    edgeTools.stop();
    holeTool.stop();
    mover.stop();
    ruler.stop();
    repeater.close();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
    clicked.clear();
    select();
    exploder.together();
  },
  async made(piece, at) {
    const reply = await post('/pick', {
      values: currentSizes(),
      pick: { part: piece.name, points: [at], reach: 0.5, makes: true },
    }).catch(() => undefined);
    return reply?.ok ? reply.json() : undefined;
  },
  async look(asked) {
    const reply = await post('/pull', asked).catch(() => undefined);
    return !reply
      ? "The builder isn't running"
      : reply.ok
        ? reply.json()
        : reply.status === 409
          ? reply.text()
          : 'Restart the viewer to pull faces';
  },
  write: n => pullWritten(n.key, { file: n.file, line: n.line, column: n.column, old: n.text }),
  apply: (owner, face) => writeShape('/pull', { owner, face }),
});

// parts moved by dragging them: the numbers of their `.offset` in the assembly follow (see editing/move.js)
export const mover = moving({
  ...shaping,
  controls,
  scene,
  knows: () => page.shapeTools.includes('move'),
  entered() {
    closeTiming();
    pushPull.stop();
    edgeTools.stop();
    holeTool.stop();
    ruler.stop();
    repeater.close();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
    clicked.clear();
    select();
    if (page.isolated) isolate();
    exploder.together(); // they are moved where they are put together
  },
  async look(part) {
    if (page.shown.report?.focus) return 'Wait until the other parts are built, then try again';
    const reply = await post('/move', { part }).catch(() => undefined);
    return !reply
      ? "The builder isn't running"
      : reply.ok
        ? (await reply.json()).look
        : reply.status === 409
          ? reply.text()
          : 'Restart the viewer to move parts';
  },
  shift(parts, by) {
    for (const p of page.pieces) if (parts.includes(p.name)) p.moved.fromArray(by).add(p.written);
    arrange();
  },
  apply: movePart,
});

// a pattern of a part, from its menu (see editing/copy.js)
export const repeater = repeating({
  redraw,
  pieces: () => page.pieces,
  look: part => askToCopy(part, { look: {} }),
  copy: (part, way) => copyPart(part, way),
  entered: () => {
    closeTiming();
    pushPull.stop();
    edgeTools.stop();
    holeTool.stop();
    mover.stop();
    sketchTool.stop();
    ruler.stop();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
  },
});

// distances and sizes, read off the model (see view/measure.js)
export const ruler = measuring({
  ...shaping,
  hitOn,
  cut: () => ($('axis').value ? plane : undefined),
  face: edgeTools.face,
  entered: () => {
    closeTiming();
    pushPull.stop();
    edgeTools.stop();
    holeTool.stop();
    sketchTool.stop();
    mover.stop();
    repeater.close();
    tester.cancel();
    edgeRule.clear();
    edgeRule.say('');
    clicked.clear();
    select();
  },
});

// tests of the parts: what holds one, what presses on it, and how far it bends (see testing/test.js)
export const tester = testing({
  renderer,
  scene,
  plane,
  redraw,
  post: (...a) => post(...a),
  pieces: () => page.pieces,
  bounds: () => page.bounds,
  arrange: () => arrange(),
  deselect: () => select(),
  // a material written in the code: one step of the undo history, and its line in the code
  wrote: edit => keepHistory([...page.history.undo, edit], []),
  look: edit => showCode(edit.file, edit.insert.at(-1)),
  found: () => offerSide('tests'),
  show: () => {
    toggleSide(true);
    showSide('tests');
  },
});

// what a language model made, shown in place of the model
export const suggested = suggesting({
  scene,
  label: $('suggested'),
  changed: () => {
    backToNow();
    arrange();
    lookFrom(camera.position.clone().sub(controls.target));
    asker.looked();
  },
});

// a part or a change described in words, whose code a language model writes (see asking/ask.js)
export const asker = askPanel({
  post: (...a) => post(...a),
  found: () => offerSide('ask'),
  // what is typed or slid is in the files first, so that it is sent, and nothing of it is lost
  ready: () => {
    let problem;
    page.queue = page.queue
      .then(async () => {
        problem = await saveAll();
      })
      .catch(() => {
        problem = "The builder isn't running";
      });
    return page.queue.then(() => problem);
  },
  show: file => {
    page.writing = undefined;
    toggleCode(true);
    showProposed(file);
  },
  hide: () => {
    page.writing = undefined;
    showProposed();
    suggested.hide();
  },
  look: lookAtSuggested,
  looking: () => suggested.showing(),
  away: () => suggested.hide(),
  write: file => showWriting(file),
  use: (id, edits, file) => useAnswer(id, edits, file),
  taken: id => page.history.undo.some(step => step.asked === id),
});

// the steps of a part's code, in its order, folded out under its row in the list of parts (see code/steps.js)
export const codeSteps = stepping({
  rows: () => page.groups.filter(g => g.row),
  source: $('source'),
  post: (...a) => post(...a),
  typed: () => Object.fromEntries([...unsavedFiles].map(([file, draft]) => [file, draft.text])),
  text: file => unsavedFiles.get(file)?.text ?? page.code.get(file),
  shown: () => page.shownFile,
  steps(parts) {
    stepsRead(parts);
    flatSketch.shapes(codeSteps.shapes());
  },
  opened: () => ahead(),
  step: (owner, n) => stepTo(owner, n),
  eye: (owner, n) => turnStep(owner, n),
  remove: (owner, n) => takeOut(owner, n),
  move: (owner, from, to) => tryMove(owner, from, to),
  order: owner => stepOrder(owner),
  sketch: (step, rules) => flatSketch.openStep(step, rules),
  solid: () => flatSketch.close(),
  marks: owner => stepMarks(owner),
  look(file, n) {
    showCode(file, (unsavedFiles.get(file)?.text ?? page.code.get(file)).split('\n')[n - 1].trim(), n - 1);
  },
});

export const renamer = renaming({ post: (...a) => post(...a), rename: renamePart });

let lent = false; // the slider is there only while E is down
export const exploder = exploding({
  slider: $('explode'),
  arrange,
  follow: followParts,
  free: forModel,
  start() {
    if (page.pieces.length < 2) {
      sayShortly('There is only one part to take apart');
      return false;
    }
    mover.stop(); // parts are moved where they are put together
    pushPull.stop();
    return true;
  },
  // its slider shows how far, as long as E is down
  scrolls(on) {
    if (on) lent = $('explode-tool').hidden;
    if (lent) openTool('explode', on);
  },
});

// the 2D sketches come with the preview, and are asked for alone when nothing in 3D needs drawing: after a build or a compile
export const flatSketch = drawnSketches({
  ask: () => askFlatSketch(),
  version: () => page.codeVersion,
  read: sketch => readSketch(sketch),
  outline: at => stepSketch(at),
  step: at => codeSteps.sketched(at),
  say: text => sayShortly(text),
  look: (file, line) => lookFromSketch(file, line),
  edit: size => editFromSketch(size),
  number: edit => writeFromSketch(edit),
  text: file => page.code.get(file),
  add: (rule, sides, names) => addRule(rule, sides, names),
});

// the model on screen as it was before the change that begins now, see instant-preview/before.js
export const compared = comparing({
  scene,
  renderer,
  redraw,
  box: $('before-after'),
  seen(name) {
    const piece = page.pieces.find(p => p.name === name);
    return piece ? (tester.shows(name) ?? isShown(piece)) : !page.isolated;
  },
  at: name => page.pieces.find(p => p.name === name)?.root.position ?? new THREE.Vector3(),
});
