import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { STLLoader } from 'three/addons/loaders/STLLoader.js';
import { SketchView } from './sketch.js';
import { comparing } from './before.js';
import { declaration, drawnSketches, ruled } from './drawn.js';
import { influence } from './influence.js';
import { madeBy } from './made.js';
import { creases, edgeLines, lineColor, strengths } from './edges.js';
import { picking } from './pick.js';
import { testing } from './test.js';
import { renaming } from './rename.js';
import { beveling } from './bevel.js';
import { holing } from './hole.js';
import { drawing } from './drawing.js';
import { pushing } from './push.js';
import { moving } from './move.js';
import { measuring } from './measure.js';
import { exploding } from './explode.js';
import { apart } from './apart.js';
import { besides, crosses, repeating } from './copy.js';
import { asking as askPanel } from './ask.js';
import { stepping } from './steps.js';
import { suggesting } from './suggested.js';

const $ = id => document.getElementById(id);

// layers from the model: label, color, printed, visible, file and find (where its code is), plus on and clear here
let groups = [];

// ---- scene

const renderer = new THREE.WebGLRenderer({ canvas: $('view'), antialias: true, alpha: true, stencil: true });
const sharp = Math.min(devicePixelRatio, 2);
renderer.setPixelRatio(sharp);
renderer.localClippingEnabled = true;
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(32, 1, 1, 3000);
camera.up.set(0, 0, 1);
const controls = new OrbitControls(camera, renderer.domElement);
scene.add(new THREE.HemisphereLight(0xffffff, 0x8890a0, 2));
const lamp = new THREE.DirectionalLight(0xffffff, 2.2);
camera.add(lamp);
lamp.position.set(60, 80, 100);
scene.add(camera);
const sketchView = new SketchView(scene, renderer.capabilities.maxFragmentUniforms);  // the instant preview
sketchView.lamp = lamp;
let sketchable = true;  // false when the model isn't written with LetCAD, until the code changes
let sketching = false, sketchAgain = false, sketchAgainTyped = true;
let typedShown = false;  // the preview has numbers typed and not saved, which no build has
let codeBuilt = true;  // the model on screen was built from the code as it is now
let trying;  // while a number is open in the code: its file, as { file, text }, with what it says now
let sketched = new Set();  // the parts the preview draws, whose meshes are hidden meanwhile

const plane = new THREE.Plane(new THREE.Vector3(-1, 0, 0), 0);
let pieces = [];
const fitRoot = new THREE.Group(); // how near parts come, drawn by drawFit
scene.add(fitRoot);
const needRoot = new THREE.Group(); // where requirements fail, drawn by drawRequirements
scene.add(needRoot);
let fit; // the shown report's clearance: gap and reach in mm, fits, and the model's title
let fitShapes = new Map(); // overlap STL file: geometry
let bounds = new THREE.Box3(new THREE.Vector3(-25, -50, -30), new THREE.Vector3(25, 40, 30));
let dirty = true;
const redraw = () => { dirty = true; };
controls.addEventListener('change', redraw);

new ResizeObserver(() => {
  const { clientWidth: w, clientHeight: h } = renderer.domElement.parentElement;
  renderer.setSize(w, h, false);
  const whole = inView();
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
  if (whole) keepInView();
  redraw();
}).observe(renderer.domElement.parentElement);

let sizeNames;  // the constants and variables on the model, made further down
let drawnAt = 0;  // when the last frame was drawn, 0 if nothing changed since
renderer.setAnimationLoop(now => {
  if (drawnAt) keepUp(now - drawnAt);
  drawnAt = dirty ? now : 0;
  if (!dirty) return;
  dirty = false;
  reach();
  renderer.render(scene, camera);
  sizeNames?.place();
  measure.place();
});

const corners = (box = bounds) => [0, 1, 2, 3, 4, 5, 6, 7].map(i => new THREE.Vector3(...['x', 'y', 'z'].map((axis, n) => box[i >> n & 1 ? 'max' : 'min'][axis])));

// What the camera draws goes from in front of the model to well behind it, however large it is or far it's zoomed out. The
// start moves along, as from 1 mm to many metres there aren't enough steps of depth to tell close faces apart
function reach() {
  const size = bounds.getSize(new THREE.Vector3()).length(), gap = bounds.distanceToPoint(camera.position);
  camera.near = Math.max((gap - size) / 2, 1);
  camera.far = Math.max((gap + size) * 3, 3000);
  camera.updateProjectionMatrix();
}

// how far away the whole model is in view from there, clear of the icons on the right
function fitDistance(direction, box = bounds) {
  const { clientWidth: w, clientHeight: h } = renderer.domElement.parentElement;
  const center = box.getCenter(new THREE.Vector3()), d = direction.clone().normalize();
  const right = new THREE.Vector3().crossVectors(camera.up, d);
  if (right.lengthSq() < 1e-6) right.set(1, 0, 0);
  const up = new THREE.Vector3().crossVectors(d, right.normalize());
  const tall = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2)), free = (length, margin) => Math.max(1 - 2 * margin / Math.max(length, 1), 0.5);
  const wide = tall * camera.aspect * free(w, $('right').offsetWidth + 24), high = tall * free(h, 24);
  return Math.max(box.getSize(new THREE.Vector3()).length() * 2, ...corners(box).map(p => {
    p.sub(center);
    return p.dot(d) + Math.max(Math.abs(p.dot(right)) / wide, Math.abs(p.dot(up)) / high);
  }));
}

function look(direction) {
  controls.target.copy(bounds.getCenter(new THREE.Vector3()));
  camera.position.copy(controls.target).addScaledVector(direction.clone().normalize(), fitDistance(direction));
  controls.update();
  redraw();
}

// a model that was whole in view stays so when it gets larger or its view smaller; one that was zoomed in on is left alone
function inView() {
  camera.updateMatrixWorld();
  return corners().every(p => { p.project(camera); return Math.max(Math.abs(p.x), Math.abs(p.y)) <= 1; });
}
function keepInView() {
  if (!inView()) look(camera.position.clone().sub(controls.target));
}

// turn the camera round the model, or another place, to look from a direction, keeping the zoom unless a distance is given
let turning;
function turnTo(direction, away, center = bounds.getCenter(new THREE.Vector3())) {
  const to = direction.clone().normalize();
  if (Math.abs(to.z) > 0.999) to.set(0, -0.001 * Math.sign(to.z || 1), to.z).normalize();  // straight up or down has no "up"
  const from = camera.position.clone().sub(controls.target);
  const distance = from.length(), far = away ?? distance, start = performance.now();
  const spin = new THREE.Quaternion().setFromUnitVectors(from.clone().normalize(), to);
  const target0 = controls.target.clone();
  cancelAnimationFrame(turning);
  const step = now => {
    const t = Math.min((now - start) / 350, 1), ease = 1 - (1 - t) ** 3;
    controls.target.lerpVectors(target0, center, ease);
    const d = from.clone().normalize().applyQuaternion(new THREE.Quaternion().slerp(spin, ease));
    camera.position.copy(controls.target).addScaledVector(d, THREE.MathUtils.lerp(distance, far, ease));
    controls.update();
    redraw();
    if (t < 1) turning = requestAnimationFrame(step);
  };
  turning = requestAnimationFrame(step);
}

// ---- view cube: a small cube that turns with the camera, click a face, edge or corner to look from there

const cubeCanvas = document.querySelector('#cube canvas');
const cubeRenderer = new THREE.WebGLRenderer({ canvas: cubeCanvas, antialias: true, alpha: true });
cubeRenderer.setPixelRatio(Math.min(devicePixelRatio, 2));
cubeRenderer.setSize(116, 116, false);
const cubeScene = new THREE.Scene();
const cubeCamera = new THREE.OrthographicCamera(-1.45, 1.45, 1.45, -1.45, 0.1, 10);
const cubeGeometry = new THREE.BoxGeometry(1.6, 1.6, 1.6).rotateX(Math.PI / 2);  // keeps side labels upright with z up
const cubeFaces = [[1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1], [0, -1, 0], [0, 1, 0]].map(v => new THREE.Vector3(...v));
let cubeLabels = ['Right', 'Left', 'Top', 'Bottom', 'Front', 'Back'];
const cubeMaterials = cubeFaces.map(() => new THREE.MeshBasicMaterial({ transparent: true }));
const cube = new THREE.Mesh(cubeGeometry, cubeMaterials);
const cubeEdges = new THREE.LineSegments(new THREE.EdgesGeometry(cubeGeometry), new THREE.LineBasicMaterial({ transparent: true }));
cubeScene.add(cube, cubeEdges);
let cubeHover = -1;

function paintCube() {
  const style = getComputedStyle(document.body);
  const dark = matchMedia('(prefers-color-scheme: dark)').matches;
  cubeMaterials.forEach((material, i) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 128, height: 128 });
    const g = canvas.getContext('2d');
    g.fillStyle = i === cubeHover ? (dark ? '#4a4020' : '#fef3c7') : (dark ? 'rgba(39,39,42,.92)' : 'rgba(255,255,255,.92)');
    g.fillRect(0, 0, 128, 128);
    g.fillStyle = i === cubeHover ? style.getPropertyValue('--accent') : (dark ? '#e4e4e7' : '#3f3f46');
    const words = cubeLabels[i].split(' ');
    const size = Math.min(26, 230 / Math.max(...words.map(w => w.length)));
    g.font = `600 ${size}px Inter, ui-sans-serif, system-ui, sans-serif`;
    g.textAlign = 'center';
    g.textBaseline = 'middle';
    words.forEach((w, n) => g.fillText(w, 64, 64 + (n - (words.length - 1) / 2) * size * 1.1));
    material.map?.dispose();
    material.map = new THREE.CanvasTexture(canvas);
    material.map.colorSpace = THREE.SRGBColorSpace;
    material.map.anisotropy = 4;
    material.needsUpdate = true;
  });
  cubeEdges.material.color.set(dark ? '#71717a' : '#a1a1aa');
  drawCube();
}

function drawCube() {
  const d = camera.position.clone().sub(controls.target).normalize();
  cubeCamera.position.copy(d).multiplyScalar(4);
  cubeCamera.up.copy(camera.up);
  cubeCamera.lookAt(0, 0, 0);
  cubeRenderer.render(cubeScene, cubeCamera);
}

// which face, and the direction to look from: near an edge or corner it takes in the neighbouring faces too
function cubeHit(e) {
  const r = cubeCanvas.getBoundingClientRect();
  const ray = new THREE.Raycaster();
  ray.setFromCamera(new THREE.Vector2((e.clientX - r.left) / r.width * 2 - 1, -(e.clientY - r.top) / r.height * 2 + 1), cubeCamera);
  const hit = ray.intersectObject(cube)[0];
  if (!hit) return;
  const p = hit.point, direction = new THREE.Vector3();
  for (const axis of ['x', 'y', 'z']) if (Math.abs(p[axis]) > 0.5) direction[axis] = Math.sign(p[axis]);
  return { face: hit.face.materialIndex, direction };
}
cubeCanvas.onpointermove = e => {
  const face = cubeHit(e)?.face ?? -1;
  if (face !== cubeHover) { cubeHover = face; paintCube(); }
};
cubeCanvas.onpointerleave = () => { cubeHover = -1; paintCube(); };
cubeCanvas.onclick = e => { const hit = cubeHit(e); if (hit) turnTo(hit.direction); };
$('home').onclick = () => turnTo(homeView.clone(), fitDistance(homeView));
let homeView = new THREE.Vector3(1, -1.3, 0.8);
controls.addEventListener('change', drawCube);
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', paintCube);
paintCube();

// the stencil counts walls in front of the cut, so solid plastic gets a flat face there
function stencil(geometry, side, op) {
  const material = new THREE.MeshBasicMaterial({
    side, colorWrite: false, depthWrite: false, depthTest: false, clippingPlanes: [plane], stencilWrite: true,
    stencilFunc: THREE.AlwaysStencilFunc, stencilFail: op, stencilZFail: op, stencilZPass: op,
  });
  return new THREE.Mesh(geometry, material);
}

// ---- colours in the Swift files: { key, owner, file, line, column, value, parts }, read by the server without a build
let codeColors = [];
let choosing; // a colour picker is open, its colour is shown before it is saved
const hex = value => parseInt(value.slice(1), 16);
// what the page shows beside the model, worked out on the server in Code2CADCore, see loadView
let view = { reads: {}, colors: { parts: {}, layers: {}, sizes: {} }, places: {}, requirements: { summary: '', details: {} } };
// which mark paints each part and layer comes from the server (Code2CADCore's ColorAssignment); the page keeps the values
const markOf = key => key === undefined ? undefined : codeColors.find(c => c.key === key);
const partColor = name => markOf(view.colors.parts[name]);
// a colour in the code for the part, then code2cad.json's for the part, then the layer's in the code, then in code2cad.json
function tintOf(name, json, group) {
  const mark = partColor(name);
  return mark ? hex(mark.value) : json ?? group.color;
}

function setColors(colors) {
  if (choosing || JSON.stringify(colors) === JSON.stringify(codeColors)) return;
  codeColors = colors;
  paintColors();
}

// the pieces and the layer swatches; a layer's picker changes its own mark, or the one all its parts share
function paintColors() {
  for (const p of pieces) p.tint = tintOf(p.name, p.json, p.group);
  for (const g of groups) {
    if (!g.swatch) continue;
    const mine = pieces.filter(p => p.group === g);
    g.row.querySelector('span').title = mine.length === 1 ? 'Double-click to rename' : 'To rename one of these parts, right-click it on the model';
    g.mark = markOf(view.colors.layers[g.label]);
    const shown = g.mark ? hex(g.mark.value) : mine[0]?.tint ?? g.color;
    g.shown = `#${shown.toString(16).padStart(6, '0')}`;
    g.swatch.style.background = g.shown;
    g.swatch.classList.toggle('editable', !!g.mark);
    g.picker.hidden = !g.mark;
    if (g.mark && !choosing) g.picker.value = g.mark.value.toLowerCase();
    g.swatch.title = g.mark ? `Colour, saved to ${g.mark.file}` : 'Give it a colour in the code to change it here: let color = "#5b8ec4"';
  }
  drawSelection();
  tintSizes();
}

async function pickColor(g, value, save) {
  const mark = g.mark;
  if (!mark) return;
  const old = choosing?.old ?? mark.value;
  choosing ??= { old };
  mark.value = value;
  paintColors();
  if (!save) return;
  choosing = undefined;
  if (value.toLowerCase() === old.toLowerCase()) return;
  notice = '';
  const edit = { file: mark.file, line: mark.line, column: mark.column, old, new: value };
  if (await saveNumbers([edit])) keepHistory([...history.undo, [edit]], []);
  else { mark.value = old; paintColors(); }
}

// part: name, layer, color and explode offset from the report; lines: its edges, from the file the report names
function makePiece(part, geometry, lines, order) {
  const name = part.name;
  const group = groups.find(g => g.label === part.layer) ?? { label: part.layer, color: 0x999999, on: true, clear: 0 };
  const tint = tintOf(name, part.color, group);
  const root = new THREE.Group();
  const solid = new THREE.Mesh(geometry, new THREE.MeshStandardMaterial({ color: tint, roughness: 0.65, side: THREE.DoubleSide }));
  lines ??= creases(geometry);
  const edges = edgeLines(lines);
  const counters = [stencil(geometry, THREE.BackSide, THREE.IncrementWrapStencilOp), stencil(geometry, THREE.FrontSide, THREE.DecrementWrapStencilOp)];
  const face = new THREE.Mesh(new THREE.PlaneGeometry(600, 600), new THREE.MeshStandardMaterial({
    color: new THREE.Color(tint).multiplyScalar(0.75), roughness: 0.9, side: THREE.DoubleSide, stencilWrite: true, stencilRef: 0,
    stencilFunc: THREE.NotEqualStencilFunc, stencilFail: THREE.ReplaceStencilOp, stencilZFail: THREE.ReplaceStencilOp, stencilZPass: THREE.ReplaceStencilOp,
  }));
  face.onAfterRender = r => r.clearStencil();
  counters.forEach(c => { c.renderOrder = order; });
  face.renderOrder = order + 0.1;
  solid.renderOrder = edges.renderOrder = 100;
  root.add(solid, edges, ...counters);
  scene.add(root, face);
  return { marks: [], moved: new THREE.Vector3(), written: new THREE.Vector3(), lines, name, group, tint, json: part.color, move: part.explode, root, solid, edges, counters, face, box: new THREE.Box3().setFromBufferAttribute(geometry.getAttribute('position')) };
}

function removePiece(p) {
  scene.remove(p.root, p.face);
  for (const m of p.marks) { p.root.remove(m); m.geometry.dispose(); }
  p.root.traverse(o => { o.geometry?.dispose(); o.material?.dispose(); });
  p.face.geometry.dispose();
  p.face.material.dispose();
}

// isolating shows one layer or one part alone, leaving each layer's own on and off as it was
let isolated; // { layer } or { part }, by name so it survives a rebuild
let suggested;  // what a language model made, shown in place of the model, see asker
const seen = p => suggested?.showing() ? false : isolated ? (isolated.part ? p.name === isolated.part : p.group.label === isolated.layer) : p.group.on;
function isolate(next) {
  isolated = next && JSON.stringify(next) !== JSON.stringify(isolated) ? next : undefined;
  if (isolated) mover.stop();  // a part is moved among the others
  // focus: while isolated, changes build only what is shown; the server builds the rest again if a change replaced it
  post('/focus', { parts: isolated ? pieces.filter(seen).map(p => p.name) : null });
  allSizes = false;
  drawIsolation();
  filterSizes();
  const layer = isolated && (groups.find(g => g.label === isolated.layer) ?? pieces.find(p => p.name === isolated.part)?.group);
  if (layer?.file) showCode(layer.file, layer.find);  // its code, at its function
  arrange();
  look(camera.position.clone().sub(controls.target));
}
function drawIsolation() {
  const name = isolated?.part?.replaceAll('_', ' ') ?? isolated?.layer;
  $('isolated').hidden = !isolated;
  $('isolated').firstChild.textContent = isolated ? `Only ${name}` : '';
  for (const g of groups) {
    g.row?.classList.toggle('aside', !!isolated && !(isolated.layer === g.label || pieces.some(p => p.name === isolated.part && p.group === g)));
    if (!g.alone) continue;
    const on = isolated?.layer === g.label;
    g.alone.setAttribute('aria-pressed', on);
    g.alone.title = on ? 'Show all again' : `Isolate: show only ${g.label}`;
  }
}
$('isolated').lastChild.onclick = () => isolate();


// each opens what it is set with, beside it. The cut is there as long as its own is open
const toolButton = name => document.querySelector(`#tools [data-tool=${name}]`);
function openTool(name, open) {
  toolButton(name).setAttribute('aria-expanded', open);
  $(`${name}-tool`).hidden = !open;
  if (name === 'cut') arrange();
}
for (const button of document.querySelectorAll('#tools [data-tool]')) button.onclick = () => openTool(button.dataset.tool, button.getAttribute('aria-expanded') !== 'true');
// past all the icons, which are in more than one column in a low window
new ResizeObserver(() => {
  const strips = [...$('right').children].map(e => e.getBoundingClientRect());
  $('set').style.right = `${strips[0].right - Math.min(...strips.map(r => r.left)) + 8}px`;
}).observe($('right'));

// where a part is and what is seen of the model, that far apart
const placed = (p, spread) => spread ? new THREE.Vector3().fromArray(goesTo(p)).multiplyScalar(spread).add(p.moved) : p.moved.clone();
// as code2cad.json says, or worked out when it says nothing of any part
let worked = {};  // { pieces, moves }, of the model on screen
function goesTo(p) {
  if (pieces.some(p => p.move.some(Boolean))) return p.move;
  if (worked.pieces !== pieces) worked = { pieces, moves: new Map(apart(pieces.map(p => p.solid.geometry.getAttribute('position').array)).map((move, i) => [pieces[i], move])) };
  return worked.moves.get(p) ?? p.move;
}
function extent(spread) {
  const all = new THREE.Box3();
  for (const p of pieces) if (seen(p)) all.union(p.box.clone().translate(placed(p, spread)));
  if (suggested?.showing()) all.union(suggested.box);
  return all.isEmpty() ? bounds : all;
}
// a model that is whole in view stays so while its parts move apart, and the view comes back with them, unless it was moved meanwhile
let went;
function followParts(spread, was) {
  const away = camera.position.clone().sub(controls.target), distance = away.length();
  if (!was) went = inView() ? { target: controls.target.clone(), distance, direction: away.clone(), center: extent(0).getCenter(new THREE.Vector3()) } : undefined;
  if (went?.at && (went.at.target.distanceTo(controls.target) > distance / 1000 || Math.abs(went.at.distance - distance) > distance / 1000)) went = undefined;
  if (!went) return;
  const box = extent(spread);
  went.at = {
    target: box.getCenter(new THREE.Vector3()).sub(went.center).add(went.target),
    distance: spread ? Math.max(went.distance, fitDistance(went.direction, box)) : went.distance,
  };
  controls.target.copy(went.at.target);
  camera.position.copy(controls.target).addScaledVector(away.normalize(), went.at.distance);
  controls.update();
}

let flipped = false;
function arrange() {
  if (isolated && !suggested?.showing() && pieces.length && !pieces.some(seen)) { isolated = undefined; drawIsolation(); post('/focus', { parts: null }); }
  const axis = $('axis').value;
  const spread = Number($('explode').value);
  for (const p of pieces) p.root.position.copy(placed(p, spread));
  bounds = extent(spread);
  toolButton('explode').setAttribute('aria-pressed', spread > 0);
  toolButton('cut').setAttribute('aria-pressed', !!axis);
  if (axis) {
    const at = THREE.MathUtils.lerp(bounds.min[axis], bounds.max[axis], Number($('cut').value));
    const sign = flipped ? 1 : -1;
    plane.normal.set(0, 0, 0);
    plane.normal[axis] = sign;
    plane.constant = -sign * at;
  }
  if (sketchView.tree) placeSketch();
  compared.place(axis ? plane : null);
  suggested?.clip(axis ? plane : null);
  for (const p of pieces) {
    p.root.visible = (tester.shows(p.name) ?? seen(p)) && !sketched.has(p.name);  // the instant preview draws it meanwhile
    p.face.visible = p.root.visible && !!axis;
    p.counters.forEach(c => { c.visible = !!axis; });
    for (const m of [p.solid.material, p.edges.material]) m.clippingPlanes = axis ? [plane] : null;
    if (axis) {
      plane.coplanarPoint(p.face.position);
      p.face.lookAt(p.face.position.clone().add(plane.normal));
    }
  }
  for (const m of marks) m.clippingPlanes = axis ? [plane] : null;
  fitRoot.visible = needRoot.visible = spread === 0 && !suggested?.showing() && !tester.showing() && !pieces.some(p => p.moved.lengthSq());  // measured where the parts are put together
  for (const root of [fitRoot, needRoot, tester.bent]) root.traverse(o => { if (o.material) o.material.clippingPlanes = axis ? [plane] : null; });
  drawSelection();
}

// the selected part keeps its colour and gets strong edges, the others turn grey
let selected; // name of a part, so it survives a rebuild
const grey = new THREE.Color(0xb4bac4);
function drawSelection() {
  if (sketchView.tree) placeSketch();  // a layer's transparency changed
  const chosen = pieces.find(p => p.name === selected && seen(p)), piece = pointing ? undefined : chosen;  // what a size changes is shown on all of them
  for (const p of pieces) {
    const color = new THREE.Color(p.tint);
    if (piece ? p !== piece : pointing) color.lerp(grey, 0.8);
    p.solid.material.color.copy(color);
    p.solid.material.emissive.copy(color).multiplyScalar(p === piece ? 0.25 : 0);
    p.face.material.color.copy(color).multiplyScalar(0.75);
    p.edges.material.uniforms.uSharp.value.copy(lineColor(color, strengths.sharp));
    p.edges.material.uniforms.uSmooth.value.copy(lineColor(color, strengths.smooth));
    p.edges.material.uniforms.uOpacity.value = piece && p !== piece || pointing ? 0.45 : 1;
    p.edges.userData.bold = p === piece ? 1.6 : 1;
    fade(p);
  }
  for (const g of groups) {
    g.row?.classList.toggle('selected', g === chosen?.group);
    if (!g.row) continue;
    g.row.hidden = pieces.length > 0 && !pieces.some(p => p.group === g);
    // its slider stays in sight, unless the one for all parts says the same
    g.row.classList.toggle('clear', g.printed ? g.slider.value !== $('opacity').value : g.clear > 0);
  }
  sizeNames?.selected();
  redraw();
}

function fade(p) {
  const clear = p.group.clear;
  for (const m of [p.solid.material, p.face.material, ...p.counters.map(c => c.material)]) {
    if (m.transparent !== clear > 0) { m.transparent = clear > 0; m.needsUpdate = true; }
  }
  for (const m of [p.solid.material, p.face.material]) { m.opacity = 1 - clear; m.depthWrite = !clear; }
  p.edges.material.uniforms.uOpacity.value *= 1 - 0.6 * clear; // an outline stays at full transparency
}

function select(name) {
  selected = name;
  pointAt();
  drawSelection();
  offerInside(name);
  codeSteps.part(pieces.find(p => p.name === name)?.group.label);
}

// ---- the code of a part that comes from letCAD's Parts library, such as HexNut's: read-only, in a tab beside the model's own files

let insideOf;  // { part, code: a promise of { key, line, text, name }, or nothing for a part of the model's own code }
function inside(part) {
  if (insideOf?.part !== part) {
    insideOf = { part, code: fetch('/inside?part=' + encodeURIComponent(part)).then(r => r.ok ? r.json() : null).catch(() => null)
      .then(found => found && { ...found, key: 'letCAD:' + found.file }) };
  }
  return insideOf.code;
}
async function offerInside(part) {
  if (!part) insideOf = undefined;  // asked again the next time, the code may have changed
  const found = part && await inside(part);
  if (part !== selected) return;
  for (const [key, other] of others) if (other.inside && (found ? key !== found.key : part || key !== shownFile)) others.delete(key);
  if (found) others.set(found.key, { text: found.text, label: found.name, note: 'letCAD, read-only', inside: true, open: () => lookInside(found) });
  drawCode();
}
const lookInside = found => showCode(found.key, found.text.split('\n')[found.line].trim(), found.line);
async function showInside(part) {
  await offerInside(part);
  const found = await inside(part);
  if (!found || selected !== part) return;
  toggleCode(true);
  lookInside(found);
}

// ---- what a size changes

let pointing = false; // changed surfaces are marked on the model
let size; // the size they are for
let asked; // the size and model that the marks are for, or are being found for
const found = new Map(); // by size and model
const marks = [
  { polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 },
  { transparent: true, opacity: 0.3, depthTest: false, depthWrite: false }, // also through the parts in front
].map(m => new THREE.MeshStandardMaterial({ color: 0xe5177b, emissive: 0x7a0c42, roughness: 0.65, side: THREE.DoubleSide, ...m }));

function pointAt(key) {
  size = key;
  findChanges();
}

// called again after every poll, so it follows the model
async function findChanges() {
  const { report, building, code: version } = shown;
  const id = size && report && JSON.stringify([size, version, report.values.map(v => v.value)]);
  if (id === asked && (!id || found.has(id) || asking)) return;
  asked = id;
  drawMarks();
  if (!id || found.has(id) || !shown.changes && (building === 'code' || building === 'draft')) return;
  const mine = asking = {};
  const result = await compareModels(size).catch(() => undefined);
  if (result) found.set(id, result);
  if (found.size > 400) found.delete(found.keys().next().value);
  if (asking !== mine) return;
  asking = undefined;
  if (asked === id) drawMarks(); // without a result the next poll tries again
}
let asking;

async function compareModels(key) {
  await new Promise(r => setTimeout(r, 150)); // not for sizes that are only passed
  if (size === key) return nudged(key);
}
// next: the sizes that come after it, which the server finds meanwhile
async function nudged(key, next = []) {
  const reply = await post('/nudge', [key, ...next]);
  if (reply.status === 404) return { error: 'Restart the viewer to see what it changes' };
  if (reply.status === 422) return { error: "Couldn't find what it changes" };
  if (!reply.ok) return;
  // the server compares the two drafts (Code2CADCore's SurfaceChanges) and sends the changed surfaces as STL
  const { parts } = await reply.json();
  const shapes = await Promise.all(parts.map(p => loader.loadAsync(p.file)));
  return { parts: parts.map((p, i) => ({ name: p.name, moves: p.moves, rates: p.rates, positions: shapes[i].getAttribute('position').array })) };
}

function drawMarks() {
  const parts = found.get(asked)?.parts ?? [];
  for (const p of pieces) {
    for (const m of p.marks) { p.root.remove(m); m.geometry.dispose(); }
    const part = parts.find(c => c.name === p.name);
    if (!part) { p.marks = []; continue; }
    const geometry = new THREE.BufferGeometry().setAttribute('position', new THREE.BufferAttribute(part.positions, 3));
    geometry.computeVertexNormals();
    p.marks = marks.map(m => Object.assign(new THREE.Mesh(geometry, m), { renderOrder: 101 }));
    p.root.add(...p.marks);
  }
  pointing = parts.length > 0;
  for (const m of marks) m.clippingPlanes = $('axis').value ? [plane] : null;
  drawSelection();
}

// the constants and variables on the model, each where it changes it (see influence.js)
let pulled;  // a constant being pulled on the model, with its value now
const shownModel = () => shown.report && (!shown.building || shown.changes) && [shown.code, shown.report.values.map(v => v.value)];
let sizing;  // what says which surfaces each of them changes, for the faces that are pulled too
sizeNames = influence(sizing = {
  camera, redraw, main: document.querySelector('main'), canvas: renderer.domElement,
  model: () => [
    ...(shown.report?.values ?? []).map(v => {
      const n = inputs.get(v.key)?.number.value ?? v.value;
      return { key: v.key, name: v.field, says: v.label, group: v.group, tint: layerOf(v.key)?.shown, built: v.toggle ? undefined : Number(v.value), value: v.toggle ? (Number(n) ? 'on' : 'off') : String(+Number(n).toFixed(3)) };
    }),
    ...(shown.report?.constants ?? []).map(c => ({ key: c.key, name: c.field, group: c.group, built: c.value, value: String(+(pulled?.key === c.key ? pulled.value : writtenNow(c)).toFixed(6)), constant: c })),
    // the requirements that drive the shape; the others are shown where they were measured, see drawRequirements
    ...needs.filter(r => !r.check).map(r => ({ key: `need:${r.key}`, name: r.label, group: r.group, value: mmText(r.value), constant: { ...r, field: r.key }, need: r })),
  ],
  state: () => { const now = shownModel(); return now && JSON.stringify(now); },
  // what one changes, kept with what the eyes in the panel found
  async find(key, next) {
    const now = shownModel(), id = now && JSON.stringify([key, ...now]);
    if (!id || found.has(id)) return found.get(id);
    const result = await nudged(key, next.filter(k => !found.has(JSON.stringify([k, ...now]))));
    if (result) { found.set(id, result); if (found.size > 400) found.delete(found.keys().next().value); }
    return result;
  },
  busy: () => !!asking || editing,
  root: part => pieces.find(p => p.name === part && (tester.shows(p.name) ?? seen(p)))?.root,
  part: () => pieces.find(p => p.name === selected && seen(p))?.name,
  size: () => bounds,
  built: () => pieces.length > 0,
  together: () => needRoot.visible,
  toggled: () => drawRequirements(),
  sees(point) {
    if ($('axis').value && plane.distanceToPoint(point) < 0) return false;
    const way = point.clone().sub(camera.position), far = way.length();
    const ray = new THREE.Raycaster(camera.position, way.normalize(), 0, far - 0.1);
    return !ray.intersectObjects(pieces.filter(p => p.group.clear < 0.3 && (tester.shows(p.name) ?? seen(p))).map(p => p.solid), false).some(h => !$('axis').value || plane.distanceToPoint(h.point) >= 0);
  },
  point(key, left) { if (key || !left || size === left) pointAt(key); },
  pulls: key => { if (key.startsWith('need:')) return false; const i = inputs.get(key); return !i?.box && !i?.choices; },
  pull: item => item.constant ? pullConstant(item.constant) : pullSize(item.key),
  open(item, anchor) {
    if (item.need) return lookAtNeed(item.need);
    const c = item.constant, place = c ? undefined : placeOf(item.key), file = c?.file ?? place?.file;
    const at = c ? code.has(file) && { file, ...declaration(code.get(file).split('\n'), c.line, c.field) } : place;
    if (at && at.line !== undefined) editPlace({ at, name: item.name, over: true, anchor, within: document.querySelector('main'), hold: on => { item.label.style.visibility = on ? 'hidden' : ''; } });
  },
});

// a constant as the code has it now: just saved, it isn't built yet
function writtenNow(c) {
  const old = code.has(c.file) ? declaration(code.get(c.file).split('\n'), c.line, c.field)?.old : undefined;
  return old === undefined ? c.value : Number(old);
}

// A size pulled on the model, as its slider would be moved: { from, min, max, whole, to(value), end(keep) }, or nothing when it can't be now
function pullSize(key) {
  const i = inputs.get(key), was = i?.number.value;
  if (!i || editing || drafts.size) return;
  showSizeCode(key);
  const to = value => { edited = true; i.number.value = i.slider.value = value; mark(); sketch(); };
  holding = true;
  return { from: Number(was), min: i.min, max: i.max, whole: i.whole, to, end(keep) {
    holding = false;
    if (!keep) i.number.value = i.slider.value = was;
    if (keep ? i.number.value !== was : true) changed();
  } };
}

// and a constant, as its number would be typed in the code
function pullConstant(c) {
  if (editing || drafts.size || !code.has(c.file)) return;
  const lines = code.get(c.file).split('\n'), at = declaration(lines, c.line, c.field);
  if (!at || !/^\d/.test(at.old ?? '')) return;
  return pullWritten(c.key, { file: c.file, line: at.line, column: at.column, old: at.old });
}
// or any number of the code. place: { file, line, column, old }
function pullWritten(key, place) {
  if (editing || drafts.size || !code.has(place.file)) return;
  const lines = code.get(place.file).split('\n'), at = place, line = lines[at.line];
  if (line?.slice(at.column, at.column + at.old.length) !== at.old) return;
  toggleCode(true);
  showCode(at.file, line.trim(), at.line);
  editing = true;
  notice = '';
  let text = at.old;
  const shownNumber = () => $('source').children[at.line]?.querySelector(`:is(var, b)[data-column="${at.column}"]`);
  const file = () => {
    lines[at.line] = line.slice(0, at.column) + text + line.slice(at.column + at.old.length);
    return { file: at.file, text: lines.join('\n') };
  };
  return { from: Number(at.old), min: 0.01, max: Infinity, whole: false,
    to(value) {
      const typed = String(+value.toFixed(6));
      text = Number(at.old) === value ? at.old : at.old.includes('.') && !typed.includes('.') ? `${typed}.0` : typed;
      pulled = { key, value };
      trying = () => text === at.old ? undefined : file();
      const number = shownNumber();
      if (number) number.textContent = text;
      sizeNames.values();
      sketch(true);
    },
    async end(keep) {
      trying = undefined;
      typedShown = false;
      if (keep && text !== at.old) {
        const edit = { ...place, new: text };
        if (await saveNumbers([edit])) keepHistory([...history.undo, [edit]], []);
        if (shownFile === at.file && line.trim() === shownLine) { shownLine = code.get(at.file).split('\n')[at.line].trim(); shownNear = [shownLine, at.line]; }
      } else sketch(true);
      editing = false;
      pulled = undefined;
      drawLater = false;
      drawCode();
      sizeNames.values();
    } };
}

function hitAt(e) {
  const r = renderer.domElement.getBoundingClientRect();
  const ray = new THREE.Raycaster();
  ray.setFromCamera(new THREE.Vector2((e.clientX - r.left) / r.width * 2 - 1, 1 - (e.clientY - r.top) / r.height * 2), camera);
  return hitOn(ray);
}
function hitOn(ray) {
  const hits = ray.intersectObjects(pieces.filter(p => tester.shows(p.name) ?? seen(p)).map(p => p.solid), false)
    .filter(h => !$('axis').value || plane.distanceToPoint(h.point) >= 0)
    .map(hit => ({ hit, piece: pieces.find(p => p.solid === hit.object) }));
  return hits.find(h => h.piece.group.clear < 0.3) ?? hits[0]; // what shows through comes first
}
const pieceAt = e => hitAt(e)?.piece;

// ⌥-click an edge or face: its edge rule, written in the rounding the caret is in (see pick.js)
const picker = picking({
  camera, renderer, redraw, post: (...a) => post(...a), sizes: () => current(),
  get editor() { return editor; },
  file: () => code.has(shownFile) ? shownFile : undefined,
  text: file => drafts.get(file)?.text ?? code.get(file),
  saved: file => code.get(file),
});
addEventListener('keydown', e => { if (e.key === 'Escape') { drawn.unpick(); picker.clear(); picker.say(''); maker.clear(); } });

// a click on a surface: the line that made it and the sizes that shape it (see made.js)
const maker = madeBy({
  main: document.querySelector('main'), redraw, post: (...a) => post(...a), sizes: () => current(), names: () => sizeNames,
  line: (file, n) => drafts.has(file) ? undefined : code.get(file)?.split('\n')[n - 1],
  inside, showInside,
  look(file, n) { const text = code.get(file)?.split('\n')[n - 1]; if (text !== undefined) { toggleCode(true); showCode(file, text.trim(), n - 1); codeSteps.line(file, n, pieces.find(p => p.name === selected)?.group.label); } },
});

// chamfers, roundings and hollows made by clicking the model: the call is written in the code of the part, one step of the undo history (see bevel.js)
let shapeTools = ['chamfer', 'fillet', 'hollow'];  // those the running c2c can write
const shaping = {
  camera, renderer, redraw, post: (...a) => post(...a), sizes: () => current(), hit: e => hitAt(e),
  pieces: () => pieces.filter(p => tester.shows(p.name) ?? seen(p)),
  owner: name => [...(shown.report?.parts ?? []), ...(shown.report?.references ?? [])].find(p => p.name === name)?.owner,
  keepsEnter: e => inField(e) || e.target.closest('button, a, summary'),  // else it applies what is picked
  twins: name => { const all = [...(shown.report?.parts ?? []), ...(shown.report?.references ?? [])], owner = all.find(p => p.name === name)?.owner; return all.filter(p => p.owner === owner).length; },
};
const bevel = beveling({
  ...shaping, knows: tool => shapeTools.includes(tool),
  entered: () => { closeTiming(); push.stop(); hole.stop(); mover.stop(); measure.stop(); repeat.close(); tester.cancel(); picker.clear(); picker.say(''); select(); },
  apply: asked => writeShape('/bevel', asked),
});

// what a hole or a sketch needs to know of the code of a part, or what is wrong
async function holeLook(owner) {
  const reply = await post('/hole', { owner }).catch(() => undefined);
  return !reply ? "The builder isn't running" : reply.ok ? reply.json() : reply.status === 409 ? reply.text() : 'Restart the viewer to change shapes';
}
// holes and cutouts placed on a surface, written the same way (see hole.js)
const hole = holing({
  ...shaping, knows: () => shapeTools.includes('hole'), side: bevel.side, face: bevel.face, ask: bevel.ask,
  entered: () => { closeTiming(); push.stop(); bevel.stop(); mover.stop(); measure.stop(); repeat.close(); tester.cancel(); picker.clear(); picker.say(''); select(); },
  look: owner => holeLook(owner),
  apply: (owner, asked) => writeShape('/hole', { owner, hole: asked }),
});

// a sketch drawn on a face and extruded, written the same way (see drawing.js). It stops the other shape tools itself, and they stop it
const pen = drawing({
  ...shaping, controls, knows: () => shapeTools.includes('draw'), face: bevel.face, axes: hole.axes,
  entered: () => { closeTiming(); measure.stop(); repeat.close(); tester.cancel(); picker.clear(); picker.say(''); maker.clear(); select(); },
  look: owner => holeLook(owner), turnTo: (direction, box) => turnTo(direction, 1.1 * fitDistance(direction, box), box.getCenter(new THREE.Vector3())),
  apply: (owner, drawing) => writeShape('/draw', { owner, drawing }),
});

// faces pulled out or pushed in: a number of the code follows, or the face goes alone, written the same way (see push.js)
const push = pushing({
  ...shaping, controls, scene, knows: () => shapeTools.includes('pull'), sizing, face: bevel.face, axes: hole.axes,
  entered() {
    closeTiming(); bevel.stop(); hole.stop(); mover.stop(); measure.stop(); repeat.close(); tester.cancel(); picker.clear(); picker.say(''); maker.clear(); select();
    explode.together();
  },
  async made(piece, at) {
    const reply = await post('/pick', { values: current(), pick: { part: piece.name, points: [at], reach: 0.5, makes: true } }).catch(() => undefined);
    return reply?.ok ? reply.json() : undefined;
  },
  async look(asked) {
    const reply = await post('/pull', asked).catch(() => undefined);
    return !reply ? "The builder isn't running" : reply.ok ? reply.json() : reply.status === 409 ? reply.text() : 'Restart the viewer to pull faces';
  },
  write: n => pullWritten(n.key, { file: n.file, line: n.line, column: n.column, old: n.text }),
  apply: (owner, face) => writeShape('/pull', { owner, face }),
});

// parts moved by dragging them: the numbers of their `.offset` in the assembly follow (see move.js)
const mover = moving({
  ...shaping, controls, scene, knows: () => shapeTools.includes('move'),
  entered() {
    closeTiming(); push.stop(); bevel.stop(); hole.stop(); measure.stop(); repeat.close(); tester.cancel(); picker.clear(); picker.say(''); maker.clear(); select();
    if (isolated) isolate();
    explode.together();  // they are moved where they are put together
  },
  async look(part) {
    if (shown.report?.focus) return 'Wait until the other parts are built, then try again';
    const reply = await post('/move', { part }).catch(() => undefined);
    return !reply ? "The builder isn't running" : reply.ok ? (await reply.json()).look : reply.status === 409 ? reply.text() : 'Restart the viewer to move parts';
  },
  shift(parts, by) {
    for (const p of pieces) if (parts.includes(p.name)) p.moved.fromArray(by).add(p.written);
    arrange();
  },
  apply: movePart,
});

// a pattern of a part, from its menu (see copy.js)
const repeat = repeating({
  redraw, pieces: () => pieces, look: part => askToCopy(part, { look: {} }), copy: (part, way) => copyPart(part, way),
  entered: () => { closeTiming(); push.stop(); bevel.stop(); hole.stop(); mover.stop(); pen.stop(); measure.stop(); tester.cancel(); picker.clear(); picker.say(''); },
});

// distances and sizes, read off the model (see measure.js)
const measure = measuring({
  ...shaping, hitOn, cut: () => $('axis').value ? plane : undefined, face: bevel.face,
  entered: () => { closeTiming(); push.stop(); bevel.stop(); hole.stop(); pen.stop(); mover.stop(); repeat.close(); tester.cancel(); picker.clear(); picker.say(''); maker.clear(); select(); },
});

// tests of the parts: what holds one, what presses on it, and how far it bends (see test.js)
const tester = testing({
  renderer, scene, plane, redraw, post: (...a) => post(...a), pieces: () => pieces, bounds: () => bounds,
  arrange: () => arrange(), deselect: () => select(),
  // a material written in the code: one step of the undo history, and its line in the code
  wrote: edit => keepHistory([...history.undo, edit], []), look: edit => showCode(edit.file, edit.insert.at(-1)),
  found: () => offer('tests'), show: () => { toggleSide(true); showSide('tests'); },
});

suggested = suggesting({
  scene, label: $('suggested'),
  changed: () => { arrange(); look(camera.position.clone().sub(controls.target)); asker.looked(); },
});
$('suggested').lastChild.onclick = () => suggested.hide();
let taken = false;  // it's in the model, whose build takes its place
function take(on) {
  taken = on;
  $('suggested').firstChild.textContent = on ? 'In your code, building it…' : 'Suggested, not in your code yet';
  $('suggested').lastChild.hidden = on;
}
function lookAtSuggested(preview) {
  take(false);
  compared.clear();
  if (sketchView.tree) hideSketch();
  return suggested.show(preview);
}

// a part or a change described in words, whose code a language model writes (see ask.js)
const asker = askPanel({
  post: (...a) => post(...a), found: () => offer('ask'),
  // what is typed or slid is in the files first, so that it is sent, and nothing of it is lost
  ready: () => { let problem; steps = steps.then(async () => { problem = await saveAll(); }).catch(() => { problem = "The builder isn't running"; }); return steps.then(() => problem); },
  show: file => { writes = undefined; toggleCode(true); showProposed(file); }, hide: () => { writes = undefined; showProposed(); suggested.hide(); }, look: lookAtSuggested, looking: () => suggested.showing(), away: () => suggested.hide(), write: file => showWriting(file),
  use: (id, edits, file) => useAnswer(id, edits, file), taken: id => history.undo.some(step => step.asked === id),
});

// the steps of a part's code, in its order, folded out under its row in the list of parts (see steps.js)
const codeSteps = stepping({
  rows: () => groups.filter(g => g.row), source: $('source'), post: (...a) => post(...a),
  typed: () => Object.fromEntries([...drafts].map(([file, draft]) => [file, draft.text])),
  text: file => drafts.get(file)?.text ?? code.get(file), shown: () => shownFile,
  look(file, n) { toggleCode(true); showCode(file, (drafts.get(file)?.text ?? code.get(file)).split('\n')[n - 1].trim(), n - 1); },
});

// ---- the left panel: one thing at a time, chosen by its icon

const sideButton = name => document.querySelector(`#sides [data-side=${name}]`);
function showSide(name) {
  if (!$(`side-${name}`).hidden) return;
  for (const b of document.querySelectorAll('#sides button')) {
    b.setAttribute('aria-pressed', b.dataset.side === name);
    $(`side-${b.dataset.side}`).hidden = b.dataset.side !== name;
  }
  tester.turned();
}
// files and tests are there once the server has answered; the one used last is shown again then
function offer(name) {
  if (!sideButton(name).hidden) return;
  sideButton(name).hidden = false;
  if (localStorage.getItem('code2cad.side') === name) showSide(name);
}
for (const b of document.querySelectorAll('#sides button')) {
  b.setAttribute('aria-pressed', b.dataset.side === 'sizes');
  b.onclick = () => { localStorage.setItem('code2cad.side', b.dataset.side); showSide(b.dataset.side); };
}
if (localStorage.getItem('code2cad.side') === 'checks') showSide('checks');

// a dot on an icon while something behind it fails, as it may not be the one shown
function markChecks() {
  const kinds = fit && fitList ? fitList.items.filter(i => fit.fits[i.index]).map(i => i.kind) : [];
  const bad = kinds.includes('overlap'), close = kinds.includes('close'), failed = needs.filter(r => r.status === 'failed').length;
  const button = sideButton('checks');
  button.dataset.mark = bad ? 'bad' : close ? 'close' : '';
  button.setAttribute('aria-label', bad ? 'Fit, parts overlap' : close ? 'Fit, parts are too close' : 'Fit');
  $('no-checks').hidden = !$('fit').hidden;
  sideButton('sizes').dataset.mark = failed ? 'bad' : '';
  sideButton('sizes').setAttribute('aria-label', failed ? 'Sizes, a requirement is not met' : 'Sizes');
  $('constants').querySelector('em').textContent = failed ? `${failed} not met` : '';
}

// without dragging, a click shows the code of that part and a right-click its menu, or the one to add a part where there is none
let pressed;
renderer.domElement.addEventListener('pointerdown', e => { pressed = [e.clientX, e.clientY]; });
renderer.domElement.addEventListener('pointerup', e => {
  if (!pressed || Math.hypot(e.clientX - pressed[0], e.clientY - pressed[1]) > 4) return;
  if (bevel.on()) return e.button === 0 && !e.ctrlKey ? bevel.click(hitAt(e), e.shiftKey) : undefined;
  if (hole.on()) return e.button === 0 && !e.ctrlKey ? hole.click(hitAt(e)) : undefined;
  if (pen.on()) return e.button === 0 && !e.ctrlKey ? pen.click(hitAt(e)) : undefined;
  if (push.on()) return e.button === 0 && !e.ctrlKey ? push.click(hitAt(e)) : undefined;
  if (mover.on()) return e.button === 0 && !e.ctrlKey ? mover.click(hitAt(e)) : undefined;
  if (measure.on()) return e.button === 0 && !e.ctrlKey ? measure.click(e) : undefined;
  if (e.button === 0 && e.altKey) {
    const found = hitAt(e);
    if (found) picker.click(found.piece, found.hit, e.shiftKey);
    return;
  }
  if (tester.picking()) return e.button === 0 ? tester.click(hitAt(e)) : undefined;
  const piece = pieceAt(e);
  maker.clear();
  select(piece?.name);
  const menu = e.button === 2 || (e.button === 0 && e.ctrlKey);
  if (!piece) return menu ? openAddMenu(e.clientX, e.clientY) : undefined;
  if (menu) return openMenu(piece.name, e);
  if (e.button !== 0) return;
  // the line that made the surface, or the part where that can't be told
  maker.click(piece, hitAt(e).hit).then(found => { if (!found && selected === piece.name) showPart(piece.name, piece.group); });
});

// ---- export

// a part's struct, in the model or in the library
function showPart(name, group) {
  if (group.file) showCode(group.file, group.find); else showInside(name);
}

let exportName; // part the menu is open for
let shown = {}; // state of the model on screen
let nameProblem = ''; // why the part the menu is open for can't be renamed

function openMenu(name, e) {
  exportName = name;
  const menu = $('menu');
  menu.firstChild.textContent = name.replaceAll('_', ' ').replace(/^./, c => c.toUpperCase());
  nameProblem = '';
  drawMenu();
  checkName();
  $('isolate').lastChild.textContent = isolated?.part === name ? 'Show all' : 'Isolate';
  const isReference = !!shown.report?.references.some(p => p.name === name);
  $('reference').lastChild.textContent = isReference ? 'Make this part' : 'Use as reference only';
  $('reference').title = isReference ? 'A part you make: exported, checked and tested' : 'Only shown, not made: the other parts are still checked against it';
  $('reference').classList.toggle('dashed', !isReference);
  const made = tester.madeOfChoice(name), row = $('made-of');
  row.querySelector('select')?.remove();
  row.hidden = !made;
  if (made) {
    made.addEventListener('change', () => { menu.hidden = true; });
    row.append(made);
  }
  const piece = pieces.find(p => p.name === name);
  for (const b of menu.querySelectorAll('[data-mirror]')) {
    const { mirror: axis, title } = b.dataset;
    b.disabled = !piece || crosses(piece, axis);
    b.title = b.disabled ? "It's in the middle, so the mirrored one would be in it" : title;
  }
  menu.hidden = false;
  menu.style.left = `${Math.min(e.clientX, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${Math.min(e.clientY, innerHeight - menu.offsetHeight - 8)}px`;
  $('isolate').focus();
}

// asked again when the state changes while the menu is open: a part can be renamed as soon as the model is built
function checkName() {
  const name = exportName;
  renamer.check(name).then(({ problem }) => {
    if (exportName !== name || (problem ?? '') === nameProblem) return;
    nameProblem = problem ?? '';
    drawMenu();
  });
}

// a draft has no threads, so only the exact model can be exported
function drawMenu() {
  drawExport();
  $('rename').disabled = !!nameProblem;
  const { report, building } = shown;
  const ready = report && !report.draft && building !== 'code' && building !== 'draft';
  $('export-3mf').disabled = $('export-stl').disabled = $('export-step').disabled = !ready;
  $('export-3mf').hidden = !report?.parts.some(p => p.name === exportName);  // for slicers, so only what is printed
  $('menu').lastChild.textContent = !ready ? (building ? 'Ready when the exact model is built' : 'Press Rebuild first, this is only a draft')
    : nameProblem || (report.problems.length ? 'Some checks failed, see the list on the left' : '');
}

// The whole model: the printed parts laid out for a slicer, or everything where it belongs for CAD
function drawExport() {
  const { report, building } = shown;
  const ready = report && !report.draft && !report.focus && building !== 'code' && building !== 'draft';
  for (const b of $('export-menu').querySelectorAll('button')) b.disabled = !ready || b.dataset.file !== 'assembly.step' && !report.parts.length;
  $('export-menu').lastChild.textContent = ready ? (report.problems.length ? 'Some checks failed, see the list on the left' : '')
    : report?.focus && !building ? 'Show all parts first' : building ? 'Ready when the exact model is built' : 'Press Rebuild first, this is only a draft';
}
function showExport(on) {
  $('export-menu').hidden = !on;
  $('export').setAttribute('aria-expanded', on);
}
$('export').onclick = () => {
  if (!$('export-menu').hidden) return showExport(false);
  drawExport();
  showExport(true);
  const at = $('export').getBoundingClientRect(), menu = $('export-menu');
  menu.style.left = `${Math.max(8, at.left - menu.offsetWidth - 10)}px`;
  menu.style.top = `${Math.max(8, Math.min(at.top - 6, innerHeight - menu.offsetHeight - 8))}px`;
  menu.querySelector('button:enabled')?.focus();
};
for (const b of $('export-menu').querySelectorAll('button')) b.onclick = async () => {
  showExport(false);
  const { report, base } = shown, file = b.dataset.file;
  const reply = await fetch(base + file).catch(() => undefined);
  // an example that was ready to open gets its STEP with its first build here
  if (!reply?.ok) return picker.say(reply ? `The ${b.firstChild.textContent} file isn't made yet, try again in a moment` : "Can't export, the builder isn't running");
  const link = Object.assign(document.createElement('a'), { href: URL.createObjectURL(await reply.blob()), download: `${report.title.replace(/[/\\:]/g, '-')}.${file.split('.').pop()}` });
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60000);
};

// a part's file in a URL: its name can have a space, # or %
const inURL = file => file.split('/').map(encodeURIComponent).join('/');

function download(kind) {
  const { report, base } = shown;
  const part = [...report.parts, ...report.references].find(p => p.name === exportName);
  const file = part.file.replace(/^stl\//, `${kind}/`).replace(/\.stl$/, `.${kind}`);  // stl/x.stl is step/x.step and 3mf/x.3mf
  Object.assign(document.createElement('a'), { href: base + inURL(file), download: `${part.name}.${kind}` }).click();
  $('menu').hidden = true;
}
$('isolate').onclick = () => { $('menu').hidden = true; isolate({ part: exportName }); };
$('rename').onclick = () => {
  const at = $('menu').getBoundingClientRect();
  $('menu').hidden = true;
  renamer.open(exportName, { left: at.left + 15, top: at.top + 13 });
};
$('reference').onclick = () => { $('menu').hidden = true; referPart(exportName); };
$('duplicate').onclick = () => {
  $('menu').hidden = true;
  const piece = pieces.find(p => p.name === exportName);
  if (piece) sayCopied(exportName, { duplicate: { by: besides(piece, pieces) } });
};
for (const b of $('menu').querySelectorAll('[data-mirror]')) b.onclick = () => { $('menu').hidden = true; sayCopied(exportName, { mirror: { axis: b.dataset.mirror } }); };
$('repeat-part').onclick = async () => {
  $('menu').hidden = true;
  const part = exportName, problem = shown.report?.focus ? 'Show all parts first' : await repeat.open(part);
  if (problem) picker.say(`${spoken(part)} can't be repeated. ${problem}`);
};
$('delete-part').onclick = () => { $('menu').hidden = true; deletePart(exportName); };
$('test-part').onclick = () => { $('menu').hidden = true; tester.add(exportName); };
$('export-3mf').onclick = () => download('3mf');
$('export-stl').onclick = () => download('stl');
$('export-step').onclick = () => download('step');
addEventListener('pointerdown', e => {
  for (const id of ['menu', 'file-menu', 'add-menu']) if (!$(id).contains(e.target)) $(id).hidden = true;
  if (!$('export-menu').contains(e.target) && !$('export').contains(e.target)) showExport(false);
  if (!$('open-menu').contains(e.target) && !$('open').contains(e.target)) showOpenMenu(false);
}, true);

// right-click a file or folder in the tree
let menuPath;
$('side-files').addEventListener('contextmenu', e => {
  const item = e.target.closest('[data-path]');
  if (!item) return;
  e.preventDefault();
  menuPath = item.dataset.path;
  const menu = $('file-menu');
  menu.firstChild.textContent = menuPath.split('/').pop();
  menu.hidden = false;
  menu.style.left = `${Math.min(e.clientX, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${Math.min(e.clientY, innerHeight - menu.offsetHeight - 8)}px`;
  $('reveal').focus();
});
$('reveal').onclick = () => { $('file-menu').hidden = true; post('/reveal', { path: menuPath }); };
$('copy-path').onclick = () => {
  $('file-menu').hidden = true;
  navigator.clipboard.writeText(menuPath).catch(() => {  // some browsers refuse the clipboard API, the old copy still works
    const text = Object.assign(document.createElement('textarea'), { value: menuPath });
    document.body.append(text);
    text.select();
    document.execCommand('copy');
    text.remove();
  });
};
addEventListener('keydown', e => {
  if (e.key !== 'Escape') return;
  if (tester.cancel()) return;
  if (!$('open-menu').hidden) { showOpenMenu(false); $('open').focus(); }
  else if (!$('export-menu').hidden) { showExport(false); $('export').focus(); }
  else if (!$('menu').hidden || !$('file-menu').hidden || !$('add-menu').hidden) $('menu').hidden = $('file-menu').hidden = $('add-menu').hidden = true;
  else if (e.target.matches('#source input, #code-slider input, #source textarea')) return;
  else if (selected) select();
  else if (isolated) isolate();
});

const loader = new STLLoader();
let shownId;
async function show(state) {
  const { base, report } = state;
  shownId = report.id;
  const files = [...report.parts, ...report.references];
  let loaded, lines, count = 0;
  const loadStep = () => drawSteps(buildSteps.length && document.querySelector('main').classList.contains('loading')
    ? [...buildSteps.map(s => ({ ...s, state: 'done' })), { key: 'load', label: 'Loading into the viewer', state: 'active', done: count, total: files.length }] : null);
  loadStep();
  const overlaps = (report.clearance?.fits ?? []).filter(f => f.file).map(f => f.file);
  let overlapShapes;
  try {
    [loaded, lines, overlapShapes] = await Promise.all([
      Promise.all(files.map(f => loader.loadAsync(base + inURL(f.file)).then(g => { count++; loadStep(); return g; }))),
      Promise.all(files.map(f => f.edges && fetch(base + inURL(f.edges)).then(r => r.ok ? r.json() : undefined))),
      Promise.all(overlaps.map(f => loader.loadAsync(base + inURL(f)))),
    ]);
  } catch {
    shownId = undefined; // replaced while loading, the next poll retries
    return;
  }
  if (shownId !== report.id) return [...loaded, ...overlapShapes].forEach(g => g.dispose());
  const first = pieces.length === 0, whole = inView();
  if (state.current !== false) followNames();
  makeLayers(report);
  bevel.model();
  hole.model();
  pen.model();
  repeat.model();
  suggested.hide();
  pieces.forEach(removePiece);
  pieces = files.map((f, i) => makePiece(f, loaded[i], lines[i], i + 1));
  moves = moves.filter(m => m.since === report.id);  // the others are in this model
  placeMoved();
  if (sketchView.tree && !typedShown && builtAsShown(report)) hideSketch();  // the model for these sizes is here
  fitShapes.forEach(g => g.dispose());
  fitShapes = new Map(overlaps.map((f, i) => [f, overlapShapes[i]]));
  fit = report.clearance && { ...report.clearance, title: report.title };
  needs = report.requirements ?? [];
  drawConstants(report.constants ?? []);
  if (added && pieces.some(p => p.name === added.part)) {
    selected = added.part;
    [shownFile, shownLine] = [added.file, undefined];
    drawCode();
    arrange();
    look(camera.position.clone().sub(controls.target));  // it's beside what was in view
    added = undefined;
  } else {
    arrange();
    if (whole && !first) keepInView();
  }
  mover.model();
  push.model();
  measure.model();
  compared.built(report, pieces, builtAsShown(report));
  drawFit();
  loadFits();
  loadView();
  drawRequirements();
  paintColors();
  drawMarks();
  tester.model(report);
  if (!report.draft && !report.focus) redrawThumbnail(modelFolder);
  if (first) look(new THREE.Vector3(...(report.views[0]?.direction ?? [1, -1.3, 0.8])));
}

// ---- a part's name, changed in the code by the server: one step of the undo history, whatever number of files it is in

const renamer = renaming({ post: (...a) => post(...a), rename: renamePart });
let newNames = [];  // { parts, labels } of renames the model on screen was built before
const newFiles = new Map();  // the model's files with another name, until the code is read again

// what is typed or tried here goes into the files first, so that nothing is lost; gives what is wrong, or nothing
async function saveAll() {
  notice = '';
  for (const name of [...drafts.keys()]) if (!(await saveDraft(name))) return notice;
  clearTimeout(writeTimer);
  const edits = unsaved();
  if (edits.length) {
    if (!(await saveNumbers(edits))) return notice;
    keepHistory([...history.undo, edits], []);
  }
  await tester.allSaved();
}

// gives what is wrong, or nothing
async function renamePart(part, to) {
  let problem;
  steps = steps.then(async () => {
    if ((problem = await saveAll())) return;
    const reply = await post('/rename', { part, to });
    if (!reply.ok) { problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to rename parts'; return; }
    const { rename } = await reply.json();
    if (!rename) return;  // the same name
    keepHistory([...history.undo, { renamed: true, ...rename }], []);
    notice = (rename.notes ?? []).join('. ');
    renamed(rename);
  }).catch(() => { problem = "The builder isn't running"; });
  await steps;
  return problem;
}

// The files have the new name now, the model when it's built. The page goes on with the same part, file and folds
function renamed({ parts, labels, files, type }) {
  newNames.push({ parts, labels });
  for (const [old, name] of Object.entries(files ?? {})) {
    newFiles.set(old, name);
    if (drafts.has(old)) { drafts.set(name, drafts.get(old)); drafts.delete(old); }  // typed since: saving it says that the file changed
  }
  if (type) {
    const [old, name] = type;
    shownLine = shownLine?.replace(new RegExp(`(struct|extension) ${old}(?![\\p{L}\\p{N}_])`, 'u'), `$1 ${name}`);
    for (const s of document.querySelectorAll('#sizes > details > summary')) if (s.textContent === old) s.textContent = name;
    if (openAdvanced.delete(old)) openAdvanced.add(name);
  }
  for (const g of groups) {
    const span = g.row?.querySelector('span');
    if (span) span.title = span.textContent = labels[span.textContent] ?? span.textContent;
  }
  tester.renamed(parts);
  drawFolders();
}
// ---- a new part beside the model: its shape, then its name, and the server writes its file and its line in the assembly

let added;  // { part, file } of one the model is being built with, to select when it's there
const addButton = Object.assign(document.createElement('button'), { id: 'add-part', textContent: '+', title: 'Add a part', ariaLabel: 'Add a part', ariaHasPopup: 'menu' });
addButton.onclick = () => {
  const at = addButton.getBoundingClientRect();
  openAddMenu(at.left, at.bottom + 4);
};
// also by a right-click where there is no part, on the model's background and in the list
$('layers').addEventListener('contextmenu', e => {
  if (e.defaultPrevented || e.target.closest('.layer, label, button')) return;
  e.preventDefault();
  openAddMenu(e.clientX, e.clientY);
});
async function openAddMenu(left, top) {
  if (!shown.report) return;
  const menu = $('add-menu'), choices = [...menu.querySelectorAll('button')];
  menu.hidden = false;
  menu.style.left = `${left = Math.min(left, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${top = Math.min(top, innerHeight - menu.offsetHeight - 8)}px`;
  menu.lastChild.textContent = '';
  for (const b of choices) b.disabled = true;
  const { names, problem } = isolated || shown.report?.focus ? { problem: 'Show all parts first' } : await askToAdd({});
  menu.lastChild.textContent = problem ?? '';
  for (const b of choices) {
    b.disabled = !!problem;
    b.onclick = () => {
      menu.hidden = true;
      renamer.type(names[b.dataset.shape], { left: left + 15, top: top + 13 }, name => addPart(b.dataset.shape, name), 'Adding…');
    };
  }
  if (!problem && !menu.hidden) choices[0].focus();
}
async function askToAdd(what) {
  const reply = await post('/add', what).catch(() => undefined);
  if (reply?.ok) return reply.json();
  return { problem: !reply ? "The builder isn't running" : reply.status === 409 ? await reply.text() : 'Restart the viewer to add parts' };
}

// gives what is wrong, or nothing
async function addPart(shape, name) {
  let problem;
  steps = steps.then(async () => {
    if ((problem = await saveAll())) return;
    const answer = await askToAdd({ shape, name, right: Math.max(...pieces.map(p => p.box.max.x)) });
    if ((problem = answer.problem)) return;
    const { edits, part, file } = answer.added;
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, added: { part, file } }], []);
    added = { part, file };
  }).catch(() => { problem = "The builder isn't running"; });
  await steps;
  return problem;
}
// ---- a part taken out with its file, by the menu or the Delete key. The files' text is in the history, so ⌘Z writes them back

function deletePart(part) {
  if (shown.report?.focus) return picker.say('Show all parts first, then delete it');
  const label = part.replaceAll(/[-_]/g, ' ').replace(/^./, c => c.toUpperCase());
  const alone = isolated;
  steps = steps.then(async () => {
    const problem = await saveAll();
    if (problem) return picker.say(`${label} isn't deleted: ${problem}`);
    if (alone) isolate();  // else only the part that is gone would be built
    const reply = await post('/delete', { part });
    const answer = reply.ok ? await reply.json() : { problem: reply.status === 409 ? await reply.text() : 'Restart letcad, then reload: the one running is older than this page' };
    if (!answer.deleted) {
      if (alone) isolate(alone);
      picker.say(`${label} isn't deleted. ${answer.problem}`);
      const line = answer.place && code.get(answer.place.file)?.split('\n')[answer.place.line - 1];
      if (line) showCode(answer.place.file, line);
      return;
    }
    const { edits, files, type, shows, parts } = answer.deleted;
    const what = parts.length > 1 ? `all ${parts.length} copies of ${label.replace(/ [0-9]+$/, '')}` : label;  // a pattern makes them in one line
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, deleted: { part, label, what, file: files[0] ?? shows, shows, type } }], []);
    await deleted(shows, `Deleted ${what}. ${keys('⌘Z')} brings it back`);
  }).catch(() => picker.say(`${label} isn't deleted, the builder isn't running`));
}
// a part that is made becomes one that is only shown, or the other way round
function referPart(part) {
  if (shown.report?.focus) return picker.say('Show all parts first, then change it');
  const label = part.replaceAll(/[-_]/g, ' ').replace(/^./, c => c.toUpperCase());
  steps = steps.then(async () => {
    const problem = await saveAll();
    if (problem) return picker.say(`${label} isn't changed: ${problem}`);
    const reply = await post('/reference', { part });
    if (!reply.ok) return picker.say(`${label} isn't changed. ${reply.status === 409 ? await reply.text() : 'Restart letcad, then reload: the one running is older than this page'}`);
    const { edits, isReference, place, notes } = (await reply.json()).changed;
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, refers: true }], []);
    await loadCode(codeVersion);
    const line = code.get(place.file)?.split('\n')[place.line - 1];
    if (line) showCode(place.file, line);
    const text = `${label} is now ${isReference ? 'only for reference' : 'a part you make'}. ${keys('⌘Z')} undoes it`;
    if (notes.length) picker.say([text, ...notes].join('. ')); else sayShortly(text);
  }).catch(() => picker.say(`${label} isn't changed, the builder isn't running`));
}
// ---- another one of a part, or a pattern of it
const spoken = part => part.replaceAll(/[-_]/g, ' ').replace(/^./, c => c.toUpperCase());
async function askToCopy(part, way) {
  const reply = await post('/copy', { part, way }).catch(() => undefined);
  if (reply?.ok) return reply.json();
  return { problem: !reply ? "The builder isn't running" : reply.status === 409 ? await reply.text() : 'Restart letcad, then reload: the one running is older than this page' };
}
// gives what is wrong, or nothing
async function copyPart(part, way) {
  let problem;
  steps = steps.then(async () => {
    if ((problem = shown.report?.focus ? 'Show all parts first' : await saveAll())) return;
    const answer = await askToCopy(part, way);
    if ((problem = answer.problem)) return;
    const { edits, part: copy, place } = answer.made;
    const one = copy === part ? undefined : { part: copy, file: place.file };  // of a pattern none is selected, to see them all
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, added: one, refers: true }], []);
    await loadCode(codeVersion);
    const line = code.get(place.file)?.split('\n')[place.line - 1];
    if (line) showCode(place.file, line);
    added = one;
  }).catch(() => { problem = "The builder isn't running"; });
  await steps;
  return problem;
}
async function sayCopied(part, way) {
  const problem = await copyPart(part, way);
  if (problem) picker.say(`${spoken(part)} isn't copied. ${problem}`);
}
async function deleted(shows, text) {
  added = undefined;
  select();
  await loadCode(codeVersion);
  showCode(shows, `Assembly {`);
  sayShortly(text);
}
function sayShortly(text) {
  picker.say(text);
  setTimeout(() => { if (picker.said() === text) picker.say(''); }, 6000);
}
const inField = e => e.target.closest('#code, textarea, select, [contenteditable], dialog, .menu, input:not([type=range], [type=checkbox])');
// a button clicked with the mouse doesn't keep the focus while a shape tool is on, or Enter would press it again instead of applying
addEventListener('click', e => { if (e.detail && (bevel.on() || hole.on() || push.on())) e.target.closest('main button')?.blur(); });
const forModel = e => !(e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || e.repeat || editing || inField(e)) && pieces.length > 0 && !document.querySelector('dialog[open], .menu:not([hidden])');
// the same as a click on their buttons
const shapeKeys = { c: '[data-bevel=chamfer]', f: '[data-bevel=fillet]', h: '[data-bevel=hollow]', m: '[data-move]', i: '[data-measure]', p: '[data-push]', s: '[data-draw]' };
addEventListener('keydown', e => {
  const tool = shapeKeys[e.key.toLowerCase()];
  if (!tool || !forModel(e)) return;
  e.preventDefault();
  document.querySelector(tool).click();
});
const explode = exploding({
  slider: $('explode'), arrange, follow: followParts, free: forModel,
  start() {
    if (pieces.length < 2) { sayShortly('There is only one part to take apart'); return false; }
    mover.stop();  // parts are moved where they are put together
    push.stop();
    return true;
  },
  // its slider shows how far, as long as E is down
  scrolls(on) {
    if (on) lent = $('explode-tool').hidden;
    if (lent) openTool('explode', on);
  },
});
let lent = false;
addEventListener('keydown', e => {
  if (!['Delete', 'Backspace'].includes(e.key) || e.metaKey || e.ctrlKey || e.altKey || e.repeat || !selected || editing) return;
  if (inField(e) || bevel.on() || hole.on() || push.on() || mover.on() || measure.on() || tester.picking()) return;
  e.preventDefault();
  deletePart(selected);
});

// gives what is wrong, or nothing
async function writeShape(path, asked) {
  let problem;
  steps = steps.then(async () => {
    if ((problem = await saveAll())) return;
    const reply = await post(path, asked);
    if (!reply.ok) { problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to change shapes'; return; }
    const { edits, file, find } = await reply.json();
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, bevel: true }], []);
    await loadCode(codeVersion);
    showCode(file, find);
  }).catch(() => { problem = "The builder isn't running"; });
  await steps;
  return problem;
}
// ---- a part moved in the code: shown there at once, by the model from before it, until the one with it is built

let moves = [];  // { parts, by, since: the report shown when it was written }
function placeMoved() {
  for (const p of pieces) {
    p.written.set(0, 0, 0);
    for (const m of moves) if (m.parts.includes(p.name)) p.written.add(new THREE.Vector3(...m.by));
    p.moved.copy(p.written);
  }
}
async function keepMove(parts, by) {
  // the one that is on its way to the page has the moves before this
  const now = await fetch('/state').then(r => r.json()).catch(() => undefined);
  if (now?.report && now.current !== false) return;  // built already
  moves.push({ parts, by, since: now?.report?.id ?? shownId });
  placeMoved();
  arrange();
}
// gives what is wrong, or nothing
async function movePart(part, parts, by) {
  let problem;
  steps = steps.then(async () => {
    if ((problem = await saveAll())) return;
    const reply = await post('/move', { part, by });
    if (!reply.ok) { problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to move parts'; return; }
    const { edits, place } = (await reply.json()).moved;
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, moved: { parts, by } }], []);
    await keepMove(parts, by);
    await loadCode(codeVersion);
    const line = code.get(place.file)?.split('\n')[place.line - 1];
    if (line) showCode(place.file, line.trim(), place.line - 1);
  }).catch(() => { problem = "The builder isn't running"; });
  await steps;
  return problem;
}
// ---- code a language model wrote: shown read-only beside the model's own, and one step of the undo history once it's taken

function showProposed(file) {
  for (const key of [...others.keys()]) if (others.get(key).proposed) others.delete(key);
  if (file) {
    others.clear();
    others.set('ask:' + file.name, { text: file.text, label: file.name.replace('.swift', ''), note: { deleted: 'to delete', writing: 'being written' }[file.kind] ?? 'suggested', proposed: true, git: { added: file.added, changed: [], deleted: [] } });
    [shownFile, shownLine] = ['ask:' + file.name, undefined];
  } else if (!shownFile?.startsWith('ask:')) return;
  drawCode();
}
// The file it is writing, line by line as it comes. Someone who looks at another file meanwhile isn't brought back
let writes;  // its name
function showWriting(file) {
  if (writes && !shownFile?.startsWith('ask:')) return;
  const box = $('source'), old = others.get(shownFile)?.text, end = writes !== file.name || box.scrollHeight - box.scrollTop - box.clientHeight < 40;
  if (writes === file.name && old === file.text) return;
  if (writes !== file.name) toggleCode(true);
  writes = file.name;
  showProposed({ ...file, kind: 'writing', added: [] });
  if (end) box.scrollTop = box.scrollHeight;
}
// gives what is wrong, or nothing
async function useAnswer(id, edits, file) {
  let problem;
  steps = steps.then(async () => {
    if ((problem = await saveAll())) return;
    if (isolated) isolate();  // else only that part would be built
    const reply = await post('/edits', { edits, parts: {}, back: false });
    if (!reply.ok) { problem = await reply.text(); return; }
    keepHistory([...history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, asked: id }], []);
    take(true);
    showProposed();
    await loadCode(codeVersion);
    if (code.has(file)) showCode(file);
  }).catch(() => { problem = "The builder isn't running"; });
  await steps;
  return problem;
}
async function stepRename(step, back) {
  const not = !step.asked && !step.added && !step.bevel && !step.deleted && !step.refers && !step.moved ? 'Not renamed' : back ? 'Not undone' : 'Not redone';
  const typed = step.edits.map(e => (back ? e.to ?? e.file : e.file).split('/').pop()).find(f => drafts.has(f));
  if (typed) { notice = `Save or discard what you typed in ${typed} first`; return false; }
  await tester.allSaved();
  const turned = o => back ? Object.fromEntries(Object.entries(o ?? {}).map(([a, b]) => [b, a])) : o;
  const reply = await post('/edits', { edits: step.edits, parts: turned(step.parts), back }).catch(() => undefined);
  if (!reply?.ok) {
    notice = !reply ? `${not}, the builder isn't running` : reply.status === 409 ? `${not}: ${await reply.text()}` : `${not}, restart the viewer first`;
    return false;
  }
  added = back ? step.deleted : step.added;
  renamed({ parts: turned(step.parts), labels: turned(step.labels), files: turned(step.files), type: step.type && (back ? [...step.type].reverse() : step.type) });
  if (step.asked) asker.moved(step.asked, !back);
  if (step.moved) await keepMove(step.moved.parts, step.moved.by.map(d => back ? -d : d));
  if (step.deleted && back) sayShortly(`Brought back ${step.deleted.what ?? step.deleted.label}`);
  else if (step.deleted) { if (isolated) isolate(); await deleted(step.deleted.shows, `Deleted ${step.deleted.what ?? step.deleted.label}. ${keys('⌘Z')} brings it back`); }
  return true;
}
// the model with the new names is about to be shown: what is hidden, alone, see-through or selected stays so
function followNames() {
  for (const { parts, labels } of newNames) {
    for (const g of groups) g.label = labels[g.label] ?? g.label;
    if (isolated) isolated = isolated.part ? { part: parts[isolated.part] ?? isolated.part } : { layer: labels[isolated.layer] ?? isolated.layer };
    selected = parts[selected] ?? selected;
    exportName = parts[exportName] ?? exportName;
    picked = picked?.split(' / ').map(n => parts[n] ?? n).join(' / ');
  }
  newNames = [];
}

// ---- fit between parts: overlaps in red, parts nearer than the gap asked for in orange, both listed in the panel

let picked; // the pair clicked in the list, "a / b"
const fitColors = { overlap: 0xe11d1d, close: 0xf97316, expected: 0x9ca3af };
const fitStore = () => `code2cad.gap:${fit?.title ?? ''}`;
const pairName = f => [f.a, f.b].filter(Boolean).map(n => n.replaceAll('_', ' ')).join(' / ');

// the gap set on this page, or nothing for the build's
function keptGap() {
  const kept = localStorage.getItem(fitStore());
  return kept === null || isNaN(+kept) ? undefined : +kept;
}

// which pairs to list and how, for the gap shown, from the server (Code2CADCore's FitList)
let fitList;  // { gap, text, items: [{ index, key, kind, amount, title }] }
async function loadFits() {
  const gap = keptGap();
  const reply = await fetch('/fits' + (gap === undefined ? '' : `?gap=${gap}`)).catch(() => undefined);
  fitList = reply?.ok ? await reply.json() : null;
  drawFit();
}

function drawFit() {
  for (const o of [...fitRoot.children]) {
    fitRoot.remove(o);
    if (!o.userData.shared) o.geometry?.dispose();
    o.material?.dispose();
  }
  $('fit').hidden = !fit;
  markChecks();
  if (!fit || !fitList) return redraw();
  if (document.activeElement !== $('gap')) $('gap').value = +fitList.gap.toFixed(3);
  $('gap').max = fit.reach;
  const list = fitList.items.filter(i => fit.fits[i.index]).map(i => ({ ...i, f: fit.fits[i.index] }));
  $('fit').querySelector('span').textContent = fitList.text;
  drawCheck();
  const r = Math.max(bounds.getSize(new THREE.Vector3()).length() * 0.004, 0.12);
  const axis = $('axis').value;
  const add = o => { if (o.material) o.material.clippingPlanes = axis ? [plane] : null; o.renderOrder = 102; fitRoot.add(o); };
  for (const { f, kind, key } of list) {
    const color = fitColors[kind], big = key === picked ? 1.8 : 1;
    if (f.file && fitShapes.has(f.file)) {
      const geometry = fitShapes.get(f.file);
      // solid where it can be seen, and faintly through the parts in front
      add(Object.assign(new THREE.Mesh(geometry, new THREE.MeshStandardMaterial({ color, emissive: color, emissiveIntensity: 0.35, roughness: 0.6, side: THREE.DoubleSide, polygonOffset: true, polygonOffsetFactor: -3, polygonOffsetUnits: -3 })), { userData: { shared: true } }));
      add(Object.assign(new THREE.Mesh(geometry, new THREE.MeshBasicMaterial({ color, transparent: true, opacity: key === picked ? 0.6 : 0.35, depthTest: false, depthWrite: false })), { userData: { shared: true } }));
      continue;
    }
    if (!f.points) continue;
    const [p, q] = f.points.map(a => new THREE.Vector3(...a));
    for (const at of f.distance > 0 ? [p, q] : [p]) {
      const dot = new THREE.Mesh(new THREE.SphereGeometry(r * big, 16, 12), new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true, opacity: 0.9 }));
      dot.position.copy(at);
      add(dot);
    }
    if (f.distance > 0) add(new THREE.Line(new THREE.BufferGeometry().setFromPoints([p, q]), new THREE.LineBasicMaterial({ color, depthTest: false, transparent: true })));
  }
  fitRoot.visible = Number($('explode').value) === 0 && !tester.showing() && !pieces.some(p => p.moved.lengthSq());
  $('fit').querySelector('ul').replaceChildren(...list.map(({ f, kind, key, amount, title }) => {
    const li = document.createElement('li');
    li.className = kind + (key === picked ? ' picked' : '');
    li.title = title;
    li.append(key, Object.assign(document.createElement('small'), { textContent: amount }));
    li.onclick = () => {
      picked = picked === key ? undefined : key;
      if (picked && f.points) {
        controls.target.copy(new THREE.Vector3(...f.points[0]).add(new THREE.Vector3(...f.points[1])).multiplyScalar(0.5));
        controls.update();
      }
      drawFit();
    };
    return li;
  }));
  redraw();
}
// builds look for clashes on the meshes, in a moment; Check measures the exact shapes, which can take minutes
function drawCheck() {
  const checking = shown.building === 'check';
  $('check').hidden = !fit?.quick && !checking;
  $('check').disabled = checking;
  $('check').textContent = checking ? 'Checking…' : 'Check';
  $('check').title = 'The list is from a quick check, right to a few hundredths of a mm. Check measures the exact shapes and the requirements, and draws where parts overlap, which can take minutes. Exporting everything and letcad build always do';
}
$('check').onclick = async () => {
  $('check').disabled = true;
  const reply = await post('/check', {}).catch(() => undefined);
  if (reply?.ok) return;
  notice = reply ? "Couldn't check, restart the viewer first" : "Couldn't check, the builder isn't running";
  drawCheck();
};
$('gap').oninput = () => {
  const value = Number($('gap').value);
  if ($('gap').value === '' || !(value >= 0)) return;
  localStorage.setItem(fitStore(), value);
  loadFits();
};

// ---- requirements: what the design must meet, from `code2cad: requirement` in the code. Walls and gaps are checked
// in exact builds, on the meshes until Check; where one fails is drawn on the model, larger for the one clicked. Changing one is done in the code

let needs = [];  // the shown report's requirements
let pickedNeed;  // the key of the one clicked
const mmText = n => `${+n.toFixed(2)} mm`;

// the words come from the server (Code2CADCore's RequirementText), as the Mac app shows them
const needDetail = r => view.requirements.details[r.key];

function drawRequirements() {
  for (const o of [...needRoot.children]) { needRoot.remove(o); o.geometry?.dispose(); o.material?.dispose(); }
  markChecks();
  const r0 = Math.max(bounds.getSize(new THREE.Vector3()).length() * 0.004, 0.12);
  const axis = $('axis').value;
  const add = o => { o.material.clippingPlanes = axis ? [plane] : null; o.renderOrder = 103; needRoot.add(o); };
  for (const r of needs) {
    if (r.status !== 'failed') continue;
    const big = r.key === pickedNeed ? 1.8 : 1, color = r.key === pickedNeed ? 0xdb2777 : 0xe11d1d;
    for (const s of r.spots ?? []) {
      const [p, q] = s.points.map(a => new THREE.Vector3(...a));
      for (const at of [p, q]) {
        const dot = new THREE.Mesh(new THREE.SphereGeometry(r0 * big, 16, 12), new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true, opacity: 0.9 }));
        dot.position.copy(at);
        add(dot);
      }
      add(new THREE.Line(new THREE.BufferGeometry().setFromPoints([p, q]), new THREE.LineBasicMaterial({ color, depthTest: false, transparent: true })));
    }
  }
  needRoot.visible = Number($('explode').value) === 0 && !tester.showing();
  const only = pieces.find(p => p.name === selected && seen(p))?.name, ofSelected = s => !only || s.part === only || s.other === only;
  // named on the model where they were measured: the failing ones always, the others with the constants, of the selected part if there is one
  sizeNames.needs(needs.filter(r => r.check && (r.status === 'failed' ? r.spots?.length : r.status === 'met' && r.place && sizeNames.constants() && ofSelected(r.place))).map(r => ({
    key: r.key, name: r.label, text: `${mmText((r.spots?.[0] ?? r.place).value)}, needs ${mmText(r.value)}`, failed: r.status === 'failed', picked: r.key === pickedNeed,
    points: (r.spots?.[0] ?? r.place).points, look: () => lookAtNeed(r),
  })));
  $('requirements').replaceChildren(...needs.map(r => {
    const li = Object.assign(document.createElement('li'), { className: r.status + (r.key === pickedNeed ? ' picked' : '') });
    li.title = r.status === 'failed' && r.spots?.length ? 'Click to look at where it fails and to see its code' : 'Click to see it in the code, where it is changed';
    const name = r.group && r.group !== 'Requirements' ? `${r.group}: ${r.label}` : r.label;
    const value = Object.assign(document.createElement('span'), { className: 'value', textContent: (r.check ? '≥ ' : '') + mmText(r.value) });
    li.append(Object.assign(document.createElement('b'), { textContent: name }), value);
    const detail = needDetail(r);
    if (detail) li.append(Object.assign(document.createElement('small'), { textContent: detail }));
    li.onclick = () => {
      const s = r.spots?.[0];
      if (pickedNeed !== r.key && s) {
        controls.target.copy(new THREE.Vector3(...s.points[0]).add(new THREE.Vector3(...s.points[1])).multiplyScalar(0.5));
        controls.update();
      }
      lookAtNeed(r);
    };
    return li;
  }));
  redraw();
}

function lookAtNeed(r) {
  pickedNeed = pickedNeed === r.key ? undefined : r.key;
  const line = code.get(r.file)?.split('\n')[r.line]?.trim();
  if (line) { toggleCode(true); showCode(r.file, line); }
  drawRequirements();
}

// ---- constants: the numbers the code keeps in a `let`, under the requirements, shown and changed in the code

function drawConstants(constants) {
  const count = needs.length + constants.length;
  $('constants').hidden = !count;
  $('constants').querySelector('small').textContent = count;
  $('lets').replaceChildren(...constants.map(c => {
    const li = Object.assign(document.createElement('li'), { title: 'Click to see it in the code, where it is changed' });
    li.append(Object.assign(document.createElement('b'), { textContent: c.group ? `${c.group}: ${c.label}` : c.label }),
      Object.assign(document.createElement('span'), { textContent: String(+c.value.toFixed(6)) }));
    li.onclick = () => {
      const line = code.get(c.file)?.split('\n')[c.line]?.trim();
      if (line) showCode(c.file, line);
    };
    return li;
  }));
}

// ---- sizes

const inputs = new Map();
const sizeID = v => `size:${v.key}`;  // not its bare name: a size called axis or fit would be taken for the page's own #axis or #fit
let edited = false; // changed here, and not built yet

let definitions; // everything about the sizes except their values
const openAdvanced = new Set(); // the groups whose advanced sizes are unfolded

// called again when the code adds a size or changes a default
function makeSizes(values) {
  const sections = new Map();
  const advanced = new Map(); // group: the fold its `code2cad: advanced` sizes go in, closed until opened
  const open = [...document.querySelectorAll('#sizes > details[open] > summary')].map(s => s.textContent);
  inputs.clear();
  $('sizes').replaceChildren();
  for (const v of values) {
    if (!sections.has(v.group)) {
      const section = document.createElement('details');
      section.open = open.length ? open.includes(v.group) : sections.size < 2;
      section.append(Object.assign(document.createElement('summary'), { textContent: v.group }));
      sections.set(v.group, section);
      $('sizes').append(section);
    }
    const row = Object.assign(document.createElement('div'), { className: 'size' });
    const label = Object.assign(document.createElement('label'), { textContent: v.label, htmlFor: sizeID(v) });
    const limits = { min: v.min, max: v.max, value: v.value };
    const number = Object.assign(document.createElement('input'), { type: 'number', id: sizeID(v), step: v.whole ? 1 : 'any', ...limits });
    const slider = Object.assign(document.createElement('input'), { type: 'range', step: v.whole ? 1 : v.max - v.min > 20 ? 0.1 : 0.05, ...limits });  // an Int moves in whole steps
    slider.setAttribute('aria-label', v.label);
    slider.value = v.value;
    slider.addEventListener('input', () => { edited = true; number.value = slider.value; mark(); sketch(); });
    slider.addEventListener('change', changed);
    number.addEventListener('change', () => {
      const typed = Number.parseFloat(number.value), n = v.whole ? Math.round(typed) : typed;
      number.value = Number.isFinite(n) ? Math.min(v.max, Math.max(v.min, n)) : v.standard;
      slider.value = number.value;
      changed();
    });
    const restore = Object.assign(document.createElement('button'), { className: 'restore', textContent: '×' });
    restore.onclick = () => {
      number.value = slider.value = committed(v.key);
      (box ?? slider).focus(); // the button is hidden now
      changed();
    };
    const tick = Object.assign(document.createElement('span'), { className: 'tick' });
    tick.style.setProperty('--at', Math.min(1, Math.max(0, (v.standard - v.min) / (v.max - v.min))));
    // hovering the eye marks in pink what the size changes on the model, only while it is pointed at
    const eye = Object.assign(document.createElement('button'), { type: 'button', className: 'eye', title: 'Show what this changes', ariaLabel: `Show what ${v.label} changes` });
    const look = on => { eye.classList.toggle('on', on); pointAt(on ? v.key : size === v.key ? undefined : size); };
    eye.addEventListener('pointerenter', () => look(true));
    eye.addEventListener('pointerleave', () => { if (document.activeElement !== eye) look(false); });
    eye.addEventListener('focus', () => look(true));
    eye.addEventListener('blur', () => look(false));
    const name = Object.assign(document.createElement('span'), { className: 'name' });
    name.append(label, eye);
    row.append(name, restore, number, slider, tick);
    let box, pick;
    if (v.toggle) {
      box = Object.assign(document.createElement('input'), { type: 'checkbox', id: sizeID(v) });
      box.onchange = () => { number.value = slider.value = Number(box.checked); changed(); };
      row.classList.add('switch');
      row.replaceChildren(box, label, restore);  // a switch has no eye: on or off isn't a size to nudge
    } else if (v.choices) {
      pick = choicePicker(v, value => { edited = true; number.value = slider.value = value; mark(); changed(); });
      row.classList.add('choices');
      row.replaceChildren(name, restore, pick.element);
      label.htmlFor = pick.element.tagName === 'SELECT' ? sizeID(v) : '';
      restore.onclick = () => { number.value = slider.value = committed(v.key); pick.element.focus(); changed(); };
    }
    for (const event of ['focusin', 'pointerdown']) row.addEventListener(event, e => { if (!e.target.closest('.eye')) showSizeCode(v.key); });
    if (v.advanced && !advanced.has(v.group)) {
      const fold = Object.assign(document.createElement('details'), { className: 'advanced', open: openAdvanced.has(v.group) });
      fold.append(Object.assign(document.createElement('summary'), { textContent: 'Advanced', title: 'Tuning sizes, marked `advanced` in the code' }));
      fold.addEventListener('toggle', () => { if (fold.open) openAdvanced.add(v.group); else openAdvanced.delete(v.group); });
      advanced.set(v.group, fold);
    }
    (v.advanced ? advanced.get(v.group) : sections.get(v.group)).append(row);
    inputs.set(v.key, { row, number, slider, box, pick, restore, tick, label: v.label, min: v.min, max: v.max, choices: v.choices, whole: v.whole, standard: v.standard });
  }
  for (const [group, fold] of advanced) sections.get(group).append(fold);  // after the group's other sizes
  mark();
  filterSizes();
}

// a size that can only be one of a few values: buttons side by side, or a menu when there are many
const choiceText = n => String(Number(n));
function choicePicker(v, choose) {
  const many = v.choices.length > 6 || v.choices.some(c => choiceText(c).length > 5);
  let shown = []; // the values on offer: the choices, and the current value when the code has another one
  let element;
  if (many) {
    element = Object.assign(document.createElement('select'), { id: sizeID(v) });
    element.onchange = () => choose(Number(element.value));
  } else {
    element = Object.assign(document.createElement('div'), { className: 'segments', role: 'radiogroup' });
    element.setAttribute('aria-label', v.label);
    element.onkeydown = e => {  // arrows move between the choices, like radio buttons
      const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!step) return;
      e.preventDefault();
      const buttons = [...element.children], at = buttons.indexOf(document.activeElement);
      const next = buttons[Math.min(buttons.length - 1, Math.max(0, at + step))];
      next?.focus();
      next?.click();
    };
  }
  const draw = value => {
    const values = v.choices.includes(value) || !Number.isFinite(value) ? v.choices : [...v.choices, value].sort((a, b) => a - b);
    if (String(values) !== String(shown)) {
      shown = values;
      element.replaceChildren(...values.map(c => {
        const off = !v.choices.includes(c);  // only written in the code, not one of the choices
        if (many) return Object.assign(document.createElement('option'), { value: c, textContent: choiceText(c) + (off ? ' (not a choice)' : '') });
        const b = Object.assign(document.createElement('button'), { type: 'button', textContent: choiceText(c), className: off ? 'off' : '' });
        b.setAttribute('role', 'radio');
        if (off) b.title = 'In the code, but not one of the choices';
        b.onclick = () => choose(c);
        return b;
      }));
    }
    if (many) element.value = value;
    else [...element.children].forEach((b, i) => {
      const on = values[i] === value;
      b.setAttribute('aria-checked', on);
      b.tabIndex = on || (!values.includes(value) && i === 0) ? 0 : -1;
    });
  };
  return { element, draw };
}

// while a layer or part is isolated, only the sizes its code reads (its function and those it calls) are listed
let allSizes = false;
function filterSizes() {
  const layer = isolated && (groups.find(g => g.label === isolated.layer) ?? pieces.find(p => p.name === isolated.part)?.group);
  const reads = layer && !allSizes ? view.reads[layer.label] : null;  // found by the server, Code2CADCore's RelatedSizes
  let count = 0;
  for (const [key, i] of inputs) {
    const hide = !!reads && !reads.includes(key);
    i.row.classList.toggle('unrelated', hide);
    if (!hide) count++;
  }
  for (const section of $('sizes').querySelectorAll('details')) section.classList.toggle('unrelated', !section.querySelector('.size:not(.unrelated)'));
  tintSizes();
  const filtering = !!(layer && view.reads[layer.label]);
  $('size-filter').hidden = !filtering;
  if (!filtering) return;
  $('size-filter').firstChild.textContent = allSizes ? `All sizes, ${layer.label} isolated` : `Sizes ${layer.label} uses: ${count} of ${inputs.size}`;
  $('size-filter').lastChild.textContent = allSizes ? `Only ${layer.label}'s` : 'Show all sizes';
}
$('size-filter').lastChild.onclick = () => { allSizes = !allSizes; filterSizes(); };

// a slider takes the colour of the layer whose struct declares its size, changed or not: `var diameter` in `struct Battery`
// is the Battery layer's. Sizes of a struct that is no layer's, like the model or what parts share, keep the usual one
const layerOf = key => groups.find(g => g.shown && g.label === view.colors.sizes[key]);
function tintSizes() {
  for (const [key, i] of inputs) {
    const layer = layerOf(key);
    if (layer) i.slider.style.setProperty('--fill', layer.shown);  // on the slider itself, so its copy in the code has it too
    else i.slider.style.removeProperty('--fill');
    i.slider.title = layer ? `A size of ${layer.label}` : '';
  }
  sizeNames?.values();  // their names on the model too
}

// only the sizes that differ from the Swift defaults
function current() {
  return Object.fromEntries([...inputs].filter(([, i]) => Number(i.number.value) !== i.standard).map(([k, i]) => [k, Number(i.number.value)]));
}

// the code is what counts: a size is changed when its value isn't the one in the last commit
function committed(key) {
  return placeOf(key)?.committed ?? inputs.get(key)?.standard;
}
function committedSizes() {
  return Object.fromEntries([...inputs.keys()].map(k => [k, committed(k)]));
}

function mark() {
  const now = current();
  sizeNames.values();
  for (const [key, i] of inputs) {
    const base = committed(key);
    i.row.classList.toggle('changed', Number(i.number.value) !== base);
    const was = i.box ? (base ? 'on' : 'off') : base;
    i.restore.title = `Back to ${was}, as in the last commit`;
    i.restore.ariaLabel = `${i.label}, back to ${was}`;
    i.tick.style.setProperty('--at', Math.min(1, Math.max(0, (base - i.min) / (i.max - i.min))));
    if (i.box) i.box.checked = Number(i.number.value) > 0.5;
    i.pick?.draw(Number(i.number.value));
  }
  for (const section of $('sizes').querySelectorAll('details')) section.firstChild.dataset.changed = section.querySelectorAll('.changed').length || '';
  $('save').hidden = $('save').disabled = unsaved().length === 0;  // sizes write themselves, this is left for a write that failed
  $('reset').disabled = !$('sizes').querySelector('.size.changed');
  if (JSON.stringify(now) !== drawnTrials) drawCode();
}

function setSizes(values) {
  for (const [key, i] of inputs) i.number.value = i.slider.value = values[key] ?? i.standard;
  mark();
}

const post = (path, values) => fetch(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(values) });

// ---- build timing, for who turns it on in the settings: from a change until the draft, then the exact model, is on screen

let cycle;  // the build under way or the last one; times are ms since 1970, the builder's own where it gave them
const timingColors = { compile: '#8b5cf6', shapes: '#3b82f6', mesh: '#14b8a6', references: '#a8a29e', checks: '#f97316', requirements: '#ec4899', other: '#71717a', load: '#22c55e', live: '#eab308' };
function startCycle() {
  cycle = { start: Date.now(), marks: {} };
  $('timing').hidden = !$('show-timing').checked || !!document.querySelector(':is(#bevel, #hole, #move, #repeat, #measure):not([hidden])');  // their bars are in the same place
  drawTiming();
}
function timingState(building, error) {
  if ((!cycle || cycle.marks.done) && (building === 'code' || building === 'draft')) startCycle();  // changed in an editor
  if (!cycle || cycle.marks.done) return;
  cycle.stage = building;
  if (building === 'code') cycle.compiled = true;
  if (!building && error) cycle.marks.done = Date.now(), cycle.failed = true;
  drawTiming();
}
function timingReport(report, what) {
  if (!cycle || cycle.marks.done || !report.started || report.started * 1000 < cycle.start - 1000) return;  // not from this change
  const kind = report.draft ? 'draft' : 'exact';
  if (what === 'report') cycle[kind] = report;
  else if (cycle[kind]) {
    cycle.marks[kind + 'Shown'] = Date.now();
    if (kind === 'exact') cycle.marks.done = Date.now();
  }
  drawTiming();
}

function drawTiming() {
  if (!cycle) return;
  const m = cycle.marks, now = m.done ?? Date.now(), segments = [];
  let at = cycle.start;
  const add = (key, label, ms, phase) => { segments.push({ key, label, ms: Math.max(ms, 0), phase }); at += Math.max(ms, 0); };
  // a build as its builder timed it: waiting for it (compiling first, maybe), its steps, then the rest (launch, saving)
  const build = (phase, report) => {
    if (!report) {
      const label = cycle.stage === 'code' ? 'Compiling Swift…' : `${phase === 'draft' ? 'Draft' : 'Exact'} building…`;
      return add(cycle.stage === 'code' ? 'compile' : 'live', label, now - at, phase), false;
    }
    const begin = report.started * 1000;
    if (begin - at > 50) add(phase === 'draft' && cycle.compiled ? 'compile' : 'other', phase === 'draft' && cycle.compiled ? 'Compiling Swift' : 'waiting for the builder', begin - at, phase);
    let sum = 0;
    for (const [key, label] of [['shapes', 'shapes'], ['mesh', 'meshing'], ['references', 'reference parts'], ['checks', 'clash checks']]) {
      const t = report.steps?.[key];
      if (t == null || t < 0.005) continue;
      segments.push({ key, label, ms: t * 1000, phase });
      sum += t * 1000;
    }
    const rest = report.seconds * 1000 - sum;
    if (rest >= 10) segments.push({ key: 'other', label: 'launch, saving', ms: rest, phase });
    at = begin + report.seconds * 1000;
    return true;
  };
  let going = cycle.draft || !cycle.exact ? build('draft', cycle.draft) : true;  // a quick draft can finish between two polls, unseen
  if (going && !cycle.failed) going = build('exact', cycle.exact);
  if (going && !cycle.failed) add(m.exactShown ? 'load' : 'live', m.exactShown ? 'loading into the viewer' : 'Loading…', (m.exactShown ?? now) - at, 'exact');

  const total = segments.reduce((s, x) => s + x.ms, 0) || 1, seconds = ms => `${(ms / 1000).toFixed(ms < 10000 ? 2 : 1)} s`;
  $('timing').querySelector('header span').textContent = cycle.failed ? 'failed' : m.done ? seconds(now - cycle.start) : `${seconds(now - cycle.start)}…`;
  $('timing').querySelector('.bar').replaceChildren(...segments.map(s => {
    const i = document.createElement('i');
    i.className = `${s.phase} ${s.key}`;
    i.style.flexGrow = s.ms;
    i.style.background = timingColors[s.key];
    i.title = `${s.label}: ${seconds(s.ms)}`;
    return i;
  }));
  const track = $('timing').querySelector('.track');
  track.querySelector('.mark')?.remove();
  if (m.draftShown) {
    const x = (m.draftShown - cycle.start) / Math.max(now - cycle.start, 1);
    const mark = Object.assign(document.createElement('div'), { className: `mark${x > .75 ? ' right' : x < .25 ? ' left' : ''}` });
    mark.style.left = `${Math.min(x, 1) * 100}%`;
    mark.append(Object.assign(document.createElement('small'), { textContent: `draft on screen ${seconds(m.draftShown - cycle.start)}` }));
    track.append(mark);
  }
  const rows = [];
  for (const phase of ['draft', 'exact']) {
    const mine = segments.filter(s => s.phase === phase);
    if (!mine.length) continue;
    const head = Object.assign(document.createElement('li'), { className: 'phase' });
    head.append(Object.assign(document.createElement('span'), { textContent: phase === 'draft' ? 'Draft' : 'Exact' }),
      Object.assign(document.createElement('small'), { textContent: seconds(mine.reduce((s, x) => s + x.ms, 0)) }));
    rows.push(head);
    for (const s of mine) {
      const row = document.createElement('li');
      const dot = Object.assign(document.createElement('i'), { className: phase });
      dot.style.background = timingColors[s.key];
      row.append(dot, Object.assign(document.createElement('span'), { textContent: s.label }),
        Object.assign(document.createElement('b'), { textContent: seconds(s.ms) }),
        Object.assign(document.createElement('small'), { textContent: `${Math.round(s.ms / total * 100)}%` }));
      rows.push(row);
    }
  }
  $('timing').querySelector('ol').replaceChildren(...rows);
}
function closeTiming() { $('timing').hidden = true; }
$('show-timing').checked = localStorage.getItem('code2cad.timing') === 'on';
$('show-timing').onchange = () => {
  const on = $('show-timing').checked;
  localStorage.setItem('code2cad.timing', on ? 'on' : 'off');
  $('timing').hidden = !on || !cycle;
};
$('timing').querySelector('header button').onclick = () => { $('show-timing').checked = false; $('show-timing').onchange(); };

let waiting = false; // a rebuild that could not reach the builder
async function rebuild() {
  startCycle();
  if (!sketchView.tree) loading('Building draft…');
  try {
    waiting = !(await post('/build', current())).ok;
  } catch {
    waiting = true;
    offline(true);
  }
  poll();
}

// text over the model until the new draft is on screen, or nothing to hide it
function loading(text) {
  document.querySelector('main').classList.toggle('loading', !!text);
  if (text) $('loader').querySelector('b').textContent = text;
}

// the loader's steps and a bar for all of them, timed by how long each took last time
const stepWeight = { compile: 30, shapes: 10, mesh: 3, references: 1, checks: 5, requirements: 3, load: 1 };  // seconds, before a build has been timed
let buildSteps = [];
function stepDone(s) {
  if (s.total > 1) return s.done / s.total;
  if (s.elapsed == null) return 0;
  return s.expected ? Math.min(s.elapsed / s.expected, 0.95) : 1 - Math.exp(-s.elapsed / (stepWeight[s.key] ?? 5));  // untimed creeps on
}
function drawSteps(steps) {
  $('loader').classList.toggle('steps', !!steps?.length);
  if (!steps?.length) return $('loader').querySelector('ol').replaceChildren();
  let all = 0, done = 0;
  for (const s of steps) {
    const weight = s.expected || stepWeight[s.key] || 1;
    all += weight;
    done += s.state === 'done' ? weight : s.state === 'active' ? weight * stepDone(s) : 0;
  }
  $('loader').querySelector('.bar i').style.width = `${(done / all * 100).toFixed(1)}%`;
  const seconds = t => t < 60 ? `${Math.round(t)} s` : `${Math.floor(t / 60)} min ${Math.round(t % 60)} s`;
  $('loader').querySelector('ol').replaceChildren(...steps.map(s => {
    const item = Object.assign(document.createElement('li'), { className: s.state });
    const note = s.state === 'active' ? (s.total > 1 ? `${Math.min(s.done + 1, s.total)} of ${s.total}` : s.elapsed != null ? seconds(s.elapsed) + (s.expected ? ` of ~${seconds(s.expected)}` : '') : '')
      : s.state === 'pending' && s.expected >= 1 ? `~${seconds(s.expected)}` : '';
    item.append(document.createElement('i'), Object.assign(document.createElement('span'), { textContent: s.label }), Object.assign(document.createElement('small'), { textContent: note }));
    return item;
  }));
}

function offline(on) {
  if (switching) return;
  if (on) loading();
  $('offline').hidden = !on;
  if (!on) return;
  $('status').className = 'bad';
  $('status').textContent = "The builder isn't running";
}

function changed() {
  asker.busy();
  suggested.hide();
  edited = true;
  mark();
  sketch();
  if ($('live').checked) rebuild();
  writeLater();
}

// a size let go of goes into its Swift file, so git sees it; a short wait keeps arrow-key steps to one write and one ⌘Z
let writeTimer;
function writeLater() {
  clearTimeout(writeTimer);
  writeTimer = setTimeout(() => {
    if (editing || holding) return writeLater();  // the code's own number saves itself, a drag writes when it ends
    steps = steps.then(async () => {
      const edits = unsaved();
      if (!edits.length) return;
      notice = '';
      if (await saveNumbers(edits)) keepHistory([...history.undo, edits], []);
      drawCode();
      mark();
    });
  }, 400);
}
// while a size's slider is held, the panel isn't rebuilt under it
let holding = false;
$('sizes').addEventListener('pointerdown', () => { holding = true; });
for (const end of ['pointerup', 'pointercancel']) addEventListener(end, () => { holding = false; }, true);

// ---- instant preview: the model drawn on the GPU from its LetCAD tree, while a slider moves or a number in the code changes, and until the draft is built

const builtAsShown = report => codeBuilt && report.values.every(v => Number(inputs.get(v.key)?.number.value) === v.value);

// the 2D sketches come with the preview, and are asked for alone when nothing in 3D needs drawing: after a build or a compile
const drawn = drawnSketches({
  ask: () => askDrawn(),
  text: (file, line) => code.get(file)?.split('\n')[line - 1],
  lines: file => code.get(file)?.split('\n'),
  look: (file, line) => drawnLook(file, line),
  edit: size => editDrawn(size),
  add: (rule, sides) => addRule(rule, sides),
});
// a rule for the sides picked on the sketch, written at the end of its rules; says what went wrong, if anything
async function addRule(rule, sides) {
  if (drafts.size || editing) return 'Save the code you are typing first';
  const { file } = sides[0], lines = code.get(file)?.split('\n');
  const { shown: at, ...place } = lines && ruled(sides, lines, rule) || {};
  if (at === undefined) return 'No place found for it in the code';
  const edit = { lines: true, file, ...place };
  if (!await saveLines(edit, 'added')) return notice;
  keepHistory([...history.undo, edit], []);
  lines.splice(edit.at, edit.remove.length, ...edit.insert);
  code.set(file, lines.join('\n'));
  toggleCode(true);
  showCode(file, lines[at].trim(), at);
  drawn.late('Compiling your code…');
}
function drawnLook(file, line) {
  const text = code.get(file)?.split('\n')[line - 1]?.trim();  // as it was compiled; found again in what is typed since
  if (text) { toggleCode(true); showCode(file, text, line - 1); }
}

// a size clicked on the sketch: the line that sets it is shown in the code, and its number is typed on the sketch
function editDrawn({ name, number, file, line, column, value, over, anchor, hold }) {
  let at = name ? undefined : { file, line: line - 1, column, old: number };
  if (name && code.has(file)) {
    const here = declaration(code.get(file).split('\n'), line - 1, name);
    if (here) at = { file, ...here };
    else {  // in another file: its type's other half, or outside any type. Only when no two have it
      const others = [...code].flatMap(([other, text]) => text.split('\n').flatMap((l, n) => {
        const found = new RegExp(`\\b(let|var)\\s[^/]*(?<![\\p{L}\\p{N}_.])${name}\\s*[:=]`, 'u').test(l) && declaration(l.split('\n'), 0, name);
        return found ? [{ ...found, file: other, line: n }] : [];
      }));
      if (others.length === 1) at = others[0];
    }
  }
  if (!at || !code.has(at.file)) return drawnLook(file, line);
  editPlace({ at, name, value, over, anchor, hold, within: $('drawn') });
}

// shows a line of the code and opens a field for its number, at = { file, line, column, old } from 0, `old` when it is one, over the
// box that `anchor` gives or under it
function editPlace({ at, name, value, over, anchor, hold, within }) {
  const text = code.get(at.file).split('\n')[at.line];
  toggleCode(true);
  showCode(at.file, text.trim(), at.line);
  if (!at.old || !/^\d/.test(at.old) || editing || drafts.size) return;  // worked out from others, or there is typed code to save first
  const key = [...inputs.keys()].find(k => { const p = placeOf(k); return p?.file === at.file && p.line === at.line; });
  const size = key && inputs.get(key), now = size && Number(size.number.value) !== Number(at.old) ? size.number.value : at.old;
  // the model was given another value than the one written there: changing it would do nothing
  if (value !== undefined && Math.abs(Number(now) - value) > 2e-3) return;
  // two frames: the drawing takes its new width when the code comes in beside it
  requestAnimationFrame(() => requestAnimationFrame(() => {
    const box = anchor(), panel = within.getBoundingClientRect();
    if (!box || editing) return;
    const field = Object.assign(document.createElement('label'), { className: 'drawn-edit' });
    if (name) field.append(Object.assign(document.createElement('span'), { textContent: `${name} =` }));
    const row = $('source').children[at.line], shown = row?.querySelector(`:is(var, b)[data-column="${at.column}"]`);
    openNumber({
      place: { file: at.file, line: at.line, column: at.column, old: at.old }, shown: now, typed: text.includes(': Double = '),
      put(input) {
        field.append(input);
        within.append(field);
        input.style.width = `${input.value.length + 2}ch`;
        const { width, height } = field.getBoundingClientRect();
        const left = box.left + (box.width - width) / 2 - panel.left, top = (over ? box.top + (box.height - height) / 2 : box.bottom + 4) - panel.top;
        field.style.left = `${Math.max(6, Math.min(left, panel.width - width - 6))}px`;
        field.style.top = `${Math.max(6, Math.min(top, panel.height - height - 6))}px`;
        hold(true);
      },
      follow(text) { if (shown) shown.textContent = text; },  // the code says what is typed too
      back(input, text) { if (shown) shown.textContent = text; field.remove(); hold(false); },
    });
  }));
}
let asksDrawn = 0, drawnTurn = 0, drawnShown = 0;

async function askSketch() {
  const turn = ++drawnTurn;
  const texts = Object.fromEntries([...drafts].map(([file, d]) => [file, d.text]));
  const number = trying?.();
  if (number) texts[number.file] = number.text;
  const response = await post('/sketch', { values: current(), drafts: texts });
  const tree = response.ok ? await response.json() : null;
  if (tree && !tree.none && !tree.error && turn > drawnShown) {
    drawnShown = turn;
    drawn.show(tree.sketches);
    if (tree.code === 'older') drawn.late(drafts.size ? 'Save the code to see its new rules' : 'Compiling your code…');
  }
  return tree;
}

async function askDrawn() {
  if (!sketchable || ++asksDrawn > 1) return;  // one at a time, the latest sizes next
  do {
    asksDrawn = 1;
    await askSketch().catch(() => { /* the builder is away, the poll says so */ });
  } while (asksDrawn > 1);
  asksDrawn = 0;
}

// typed: asked for by a change in the code, so an answer without it isn't shown: the change needs a compile, or isn't finished
async function sketch(typed = false) {
  if (!sketchable) return;
  if (!$('instant').checked) return drawn.open ? askDrawn() : undefined;
  if (sketching) { sketchAgain = true; sketchAgainTyped &&= typed; return; }  // one at a time, the latest sizes next
  sketching = true;
  const answer = askSketch();
  if (!sketchView.tree && (!typed || trying?.())) compare();
  try {
    const tree = await answer;
    if (tree?.none) sketchable = false;
    // shown even when the slider has moved on meanwhile, as it always has during a drag: it is newer than what is
    // on screen, and the next answer, for the latest sizes, follows straight after
    else if (tree && !tree.error && !(typed && tree.code === 'older')) {
      typedShown = tree.code === 'typed' && (drafts.size > 0 || !!trying?.());
      if (typedShown || tree.code === 'saved' || !(shown.report && builtAsShown(shown.report))) showSketch(tree);
      else if (sketchView.tree) { compared.clear(); hideSketch(); arrange(); }  // back to how it was
    }
  } catch { /* the builder is away, the poll says so */ }
  sketching = false;
  if (sketchAgain) {
    const typed = sketchAgainTyped;
    [sketchAgain, sketchAgainTyped] = [false, true];
    sketch(typed);
  }
}

// the model on screen as it was before the change that begins now, see before.js
const compared = comparing({
  scene, renderer, redraw, box: $('before-after'),
  seen(name) { const piece = pieces.find(p => p.name === name); return piece ? tester.shows(name) ?? seen(piece) : !isolated; },
  at: name => pieces.find(p => p.name === name)?.root.position ?? new THREE.Vector3(),
});
function compare() {
  const { report, building } = shown;
  if (!report || !codeBuilt || building === 'code' || building === 'draft' || !pieces.length) return;
  const values = Object.fromEntries(report.values.filter(v => v.value !== v.standard).map(v => [v.key, v.value]));
  compared.start(report, pieces, async () => (await post('/sketch', { values, drafts: {} })).json());
}

function showSketch(tree) {
  sketchView.tree = tree;
  if (tree) compared.preview(tree);
  arrange();
  if (!sketchView.tree) return;
  loading();  // the preview is what the loader was waiting to show
  const badge = $('instant-badge');
  badge.hidden = false;
  badge.querySelector('span').textContent = typedShown ? 'approximate, save the code for the exact model' : $('live').checked ? 'approximate, the exact model is on its way' : 'approximate, Rebuild makes the exact model';
  const notes = [...new Set(tree.issues ?? [])];
  const kept = (tree.parts ?? []).filter(p => p.opaque).map(p => p.name.replaceAll('_', ' '));
  if (kept.length) notes.push(`Shown from the last build: ${kept.join(', ')}`);
  badge.title = ['Drawn on the GPU from the LetCAD code, before OpenCascade builds it. Rounding a box or a cylinder, hollowing and cuts are close.', ...notes].join('\n');
  badge.querySelector('small').textContent = notes.length ? `${notes.length} not exact` : '';
}

// where the preview's parts are, their colours and which are shown, as the meshes have them
function placeSketch() {
  const names = sketchView.show(sketchView.tree, part => {
    const piece = pieces.find(p => p.name === part.name);
    const group = piece?.group ?? groups.find(g => g.label === (part.ghost ? 'Reference' : 'Parts'));
    return {
      color: piece?.tint ?? part.color ?? group?.color ?? (part.ghost ? 0xd9c65a : 0x5b8ec4),
      clear: group?.clear ?? 0,
      visible: piece ? seen(piece) : !isolated,
      // drawn from the code, which has the moves written in it
      offset: piece ? piece.root.position.clone().sub(piece.written).toArray() : [0, 0, 0],
    };
  }, $('axis').value ? plane : null);
  sketched = new Set(names);
  if (!sketched.size) hideSketch();
  redraw();
}

// a high-resolution screen has four times the pixels to trace: while the preview can't keep up, it draws a quarter of them
let slowFrames = 0;
function keepUp(time) {
  if (!sketchView.tree || renderer.getPixelRatio() === 1) return;
  slowFrames = time > 30 && time < 500 ? slowFrames + 1 : 0;  // longer is a shader being compiled, or a pause
  if (slowFrames < 3) return;
  renderer.setPixelRatio(1);
  redraw();
}

function hideSketch() {
  sketchView.hide();
  typedShown = false;
  slowFrames = 0;
  if (renderer.getPixelRatio() !== sharp) renderer.setPixelRatio(sharp);
  sketched = new Set();
  $('instant-badge').hidden = true;
  redraw();
}
// the switches are behind an icon, until it is clicked again, or anything else is
function openSettings(open) {
  $('settings').hidden = !open;
  $('open-settings').setAttribute('aria-expanded', open);
}
$('open-settings').onclick = () => openSettings($('settings').hidden);
addEventListener('pointerdown', e => { if (!$('settings').contains(e.target) && !$('open-settings').contains(e.target)) openSettings(false); }, true);
addEventListener('keydown', e => {
  if (e.key !== 'Escape' || $('settings').hidden) return;
  e.stopImmediatePropagation();
  openSettings(false);
  $('open-settings').focus();
}, true);
$('instant').onchange = () => { if ($('instant').checked) sketch(); else { compared.clear(); hideSketch(); arrange(); } };

$('build').onclick = rebuild;
$('reset').onclick = () => { setSizes(committedSizes()); changed(); };  // every size back to the last commit
$('save').onclick = () => {
  steps = steps.then(async () => {
    const edits = unsaved();
    notice = '';
    if (edits.length && await saveNumbers(edits)) keepHistory([...history.undo, edits], []);
    drawCode();
    mark();
  });
};

// ---- status

function message(lines) {
  $('messages').replaceChildren(...lines.map(([kind, text]) => Object.assign(document.createElement('li'), { className: kind, textContent: text })));
}

let busy = false;
let lastSeen;
// while something is built the server says when it's done, so it is shown at once and not at the next poll
let following = false;
async function follow() {
  if (following) return;
  following = true;
  try {
    while (shown.building && !switching && !document.hidden) {  // a browser keeps only a few requests open for all its tabs
      const { version } = shown;
      if (!(await fetch(`/changed?version=${version}&seconds=10`)).ok) break;
      while (busy) await new Promise(r => setTimeout(r, 20));
      await poll();
      if (shown.version === version) break;  // nothing new, a later poll follows again
    }
  } catch {}  // offline, which the next poll says
  following = false;
}
async function poll() {
  if (busy || switching) return;
  busy = true;
  try {
    const state = await (await fetch('/state')).json();
    const { report, building, error } = state;
    timingState(building, error);
    if (state.focus && !isolated && !building) post('/focus', { parts: null });  // a reload loses the isolation
    offline(false);
    if (waiting) {
      waiting = false;
      setTimeout(rebuild);
    }
    codeBuilt = state.current !== false;
    shapeTools = state.tools ?? [];  // one from before it said so writes the old names
    if (state.code !== codeVersion) {
      sketchable = true;
      await loadCode(state.code);
      if (shown.report) sketch(true);  // here or in another editor: when only numbers changed, shown while the code compiles
    }
    if (sketchView.tree && !typedShown && error && !building) { compared.clear(); hideSketch(); arrange(); }  // the build failed, the last good model is shown
    setColors(state.colors ?? []);
    markError(error);
    if (report) {
      const now = JSON.stringify(report.values.map(v => [v.key, v.group, v.label, v.min, v.max, v.standard, v.choices, v.whole])); // the JSON order varies
      if (now !== definitions && !holding) {
        const kept = edited && current();
        definitions = now;
        // a size that became an Int may still be held at a number with decimals
        makeSizes(report.values.map(v => ({ ...v, value: kept ? (v.whole ? Math.round(kept[v.key] ?? v.standard) : kept[v.key] ?? v.standard) : v.value })));
      }
      const matches = report.values.every(v => Number(inputs.get(v.key).number.value) === v.value);
      if (matches) edited = false;
      // built from another window, or by `make build`
      else if (!edited && report.id !== lastSeen) setSizes(Object.fromEntries(report.values.map(v => [v.key, v.value])));
      lastSeen = report.id;
      if (report.id !== shownId) {
        timingReport(report, 'report');
        await show(state);
        timingReport(report, 'shown');
      }
    }
    mark();
    if (taken && error && !building) suggested.hide();
    const waits = !sketchView.tree && !moves.length && !suggested.showing();  // a part that was moved is there already
    // the model from the last time the project was open stays as clear as it was
    const reopened = report && state.base === '/preview/last/';
    loading(reopened ? '' : building === 'code' && waits ? 'Compiling your code…' : building === 'draft' && waits ? 'Building draft…' : !report && building ? 'Loading model…' : '');
    if (state.steps) buildSteps = state.steps;
    drawSteps(building && !reopened && !suggested.showing() && ((building !== 'exact' && building !== 'check') || !report) ? state.steps : null);
    const step = state.steps?.find(s => s.state === 'active');
    const moved = shown.building !== building || shown.report?.id !== report?.id;
    // another shape: the surface that was clicked may be elsewhere
    if (maker.shown() && JSON.stringify([shown.code, shown.report?.values.map(v => v.value)]) !== JSON.stringify([state.code, report?.values.map(v => v.value)])) maker.clear();
    shown = state;
    if (moved) drawCheck();
    if (moved && building !== 'code') askDrawn();
    drawMenu();
    if (moved && !$('menu').hidden) checkName();
    tester.state(state);
    asker.state(state);
    findChanges();
    sizeNames.update();
    const stale = report && report.values.some(v => Number(inputs.get(v.key).number.value) !== v.value);
    const status = $('status');
    status.className = building ? 'busy' : error || report?.problems.length ? 'bad' : '';
    const now = step ? step.label.replace(/^./, c => c.toLowerCase()) + (step.total > 1 ? ` ${Math.min(step.done + 1, step.total)}/${step.total}` : '') : 'building';
    const before = sketchView.tree ? 'Instant preview shown' : reopened ? 'Last model shown' : '';
    status.textContent = building === 'code' ? (before ? `${before}, compiling your code…` : 'Compiling your code…')
      : building === 'draft' ? (before ? `${before}, building draft…` : 'Building draft…')
      : building === 'check' ? `Exact check: ${now}…`
      : building ? `${before || 'Draft shown'}, exact model: ${now}…`
      : error ? 'Build failed, showing the last good model'
      : !report ? 'No model yet'
      : stale ? 'These sizes are not built yet, press Rebuild'
      : report.focus ? `Built only ${report.focus.length === 1 ? report.focus[0].replaceAll('_', ' ') : `${report.focus.length} parts`}, no checks (${report.seconds.toFixed(1)} s)`
      : report.draft ? 'Draft, not checked'
      : report.problems.length ? 'Built, but checks failed'
      : report.requirements?.some(r => r.status === 'unsure') ? 'Quick checks done, a requirement is too close to tell'
      : report.clearance?.quick ? `Quick checks passed (${report.seconds.toFixed(0)} s)` : `All checks passed (${report.seconds.toFixed(0)} s)`;
    message([...(notice ? [['bad', notice]] : []), ...(error ? [['bad', error]] : []), ...(report?.problems ?? []).filter(p => !/^requirement /.test(p) && (!report.clearance || !/^(overlap|gap) .*: |touch, keep /.test(p))).map(p => ['bad', p]), ...(report?.notes ?? []).map(n => ['note', n])]);
  } catch {
    offline(true);
  }
  busy = false;
  follow();
}

// ---- code

let codeVersion;
let gitLines = new Map(); // file name: lines added, changed and deleted since the last commit
let code = new Map();
let shownFile;
let shownLine; // text to look for, so it survives edits above it
let shownNear; // [that text, the line it was on], when several lines have it
let wrong; // [file, line number] of a compile error

// a commit doesn't change the files, so look again when coming back to the page
addEventListener('focus', () => { if (codeVersion !== undefined && !switching) loadCode(codeVersion); });  // loadCode also marks the tree

async function loadCode(version) {
  const files = await (await fetch('/code')).json();
  codeVersion = version;
  code = new Map(files.filter(f => f.name !== 'main.swift').map(f => [f.name, f.text]));
  gitLines = new Map(files.map(f => [f.name, f.git]));
  while (!code.has(shownFile) && newFiles.has(shownFile)) {  // renamed, maybe twice
    const old = shownFile;
    shownFile = newFiles.get(old);
    newFiles.delete(old);
  }
  newFiles.clear();
  refreshGit();
  await loadView();
  drawCode();
}

// what the page shows beside the model, worked out on the server in Code2CADCore, as the Mac app works it out
async function loadView() {
  const reply = await fetch('/view').catch(() => undefined);
  if (!reply?.ok) return;
  view = await reply.json();
  codeSteps.refresh();
  paintColors();  // also the sliders' colours
  filterSizes();
  mark();  // changed or not comes from the last commit
  drawRequirements();
}

const escape = t => t.replace(/&/g, '&amp;').replace(/</g, '&lt;');
// Xcode's colours: what each name is comes from the server (Code2CADCore's SwiftColors), as the Mac app works it out.
// It answers in a few ms; until then the lines that didn't change keep their spans, and a changed one is read here,
// with the kinds its words had
let colored = { file: undefined, text: undefined, rows: [], lines: new Map(), words: new Map() };
let coloring = false;
const rough = /(\/\/.*$)|("(?:\\.|[^"\\])*"?)|(?<![$.\w])(\d+(?:\.\d+)?)(?![\w]|\.\d)|([A-Za-z_]\w*)/g;  // not $0.1 or pair.0
function roughSpans(line) {
  return [...line.matchAll(rough)].flatMap(m => {
    const kind = m[1] ? 'comment' : m[2] ? 'string' : m[3] ? 'number' : colored.words.get(m[4]);
    return kind ? [{ at: m.index, length: m[0].length, kind }] : [];
  });
}

// [line, its spans from its start] of each line; a comment or a string over several lines is one in each
function byLine(text, spans) {
  const rows = [];
  let start = 0, next = 0;
  for (const line of text.split('\n')) {
    const end = start + line.length, mine = [];
    while (next < spans.length && spans[next].at < end) {
      const { at, length, kind } = spans[next];
      const from = Math.max(at, start), to = Math.min(at + length, end);
      if (to > from) mine.push({ at: from - start, length: to - from, kind });
      if (at + length > end) break;  // goes on in the next line
      next++;
    }
    rows.push([line, mine]);
    start = end + 1;
  }
  return rows;
}

// asks for the shown code's colours when they aren't known yet, one question at a time, and paints it again with them
async function colorCode() {
  const now = () => [shownFile, drafts.get(shownFile)?.text ?? code.get(shownFile) ?? others.get(shownFile)?.text];
  const known = ([file, text]) => text === undefined || (colored.file === file && colored.text === text);
  if (coloring) return;
  coloring = true;
  try {
    for (let asked = now(); !known(asked); asked = now()) {
      const [file, text] = asked;
      const reply = await post('/colors', { file, text });
      if (!reply.ok) break;
      const spans = await reply.json();
      const words = new Map(spans.filter(s => !['string', 'comment', 'number'].includes(s.kind)).map(s => [text.slice(s.at, s.at + s.length), s.kind]));
      const rows = byLine(text, spans);
      colored = { file, text, rows, lines: new Map(rows), words };
      if (!known(now())) continue;
      if (drafts.has(file)) repaint(); else drawCode();
    }
  } catch {}  // the builder isn't running, the page says so
  coloring = false;
}

// row: its place in the file; a line that moved is found by its text
function paint(line, row) {
  let html = '', at = 0;
  const [known, spans] = colored.rows[row] ?? [];
  for (const span of known === line ? spans : colored.lines.get(line) ?? roughSpans(line)) {
    const text = line.slice(span.at, span.at + span.length);
    html += escape(line.slice(at, span.at));
    at = span.at + span.length;
    if (span.kind === 'string' && /^"#[0-9A-Fa-f]{6}"$/.test(text)) {  // a colour: its opening quote is drawn as a swatch, same width, click to pick
      html += `<q class="color" data-column="${span.at + 1}" data-value="${text.slice(1, -1)}"><b style="background:${text.slice(1, -1)}">"</b>${text.slice(1)}</q>`;
    } else if (span.kind === 'number' && /^\d+(\.\d+)?$/.test(text)) {  // click to change it
      html += `<var data-column="${span.at}">${text}</var>`;
    } else {
      const tag = { comment: 'i', string: 'q', keyword: 'b' }[span.kind];
      // a switch that isn't written into the file yet is shown in its place, see showTrials
      html += text === 'true' || text === 'false' ? `<b data-column="${span.at}">${text}</b>` : tag ? `<${tag}>${escape(text)}</${tag}>` : `<span class="${span.kind}">${escape(text)}</span>`;
    }
  }
  return html + escape(line.slice(at)) || ' ';
}

let editing = false;
let notice = ''; // about the last edit, stays until the next one
let drawLater = false;

function drawCode(scroll) {
  if (editing) { drawLater = true; return; }
  if (!code.has(shownFile) && !others.has(shownFile)) shownFile = [...code.keys()][0];
  const tabs = [...code.keys()].map(name => [name, name.replace('.swift', '')]);
  for (const [key, other] of others) if (key === shownFile || other.inside) tabs.push([key, `${other.label} (${other.note ?? 'read-only'})`]);
  // the same buttons stay while the files do, so a click isn't lost to a redraw between press and release
  if ([...$('files').children].map(b => b.dataset.file + b.textContent).join('\n') !== tabs.map(t => t.join('')).join('\n')) {
    $('files').replaceChildren(...tabs.map(([name, label]) => {
      const button = Object.assign(document.createElement('button'), { textContent: label, onclick: () => (others.get(name)?.open ?? showCode)(name) });
      button.dataset.file = name;
      return button;
    }));
  }
  for (const button of $('files').children) {
    const name = button.dataset.file, label = button.textContent;
    button.setAttribute('aria-pressed', name === shownFile);
    button.classList.toggle('unsaved', drafts.has(name));
    const git = gitLines.get(name);
    const changed = !!git && !!(git.added.length || git.changed.length || git.deleted.length);
    button.classList.toggle('uncommitted', changed);
    if (changed) button.setAttribute('aria-label', button.title = `${label}, changed since the last commit`);
    else { button.removeAttribute('title'); button.removeAttribute('aria-label'); }
  }
  markTreeFile();
  const draft = drafts.get(shownFile);
  typingAt = document.activeElement === editor ? [editor.selectionStart, editor.selectionEnd] : null;  // kept if the text is set again
  const lines = (draft?.text ?? code.get(shownFile) ?? others.get(shownFile)?.text ?? '').trimEnd().split('\n');
  let on = shownLine ? lines.findIndex(l => l.includes(shownLine)) : -1;
  if (on >= 0 && shownNear?.[0] === shownLine) {
    const off = i => Math.abs(i - shownNear[1]);
    lines.forEach((l, i) => { if (l.trim() === shownLine && (lines[on].trim() !== shownLine || off(i) < off(on))) on = i; });
  }
  const git = draft ? null : gitLines.get(shownFile) ?? others.get(shownFile)?.git;  // its lines are the saved file's
  const rows = lines.map((text, i) => {
    const row = document.createElement('div');
    row.innerHTML = paint(text, i);
    row.classList.toggle('on', i === on);
    if (i === on) row.querySelectorAll('var').forEach(v => { v.tabIndex = 0; });
    row.classList.toggle('wrong', wrong?.[0] === shownFile && wrong[1] === i + 1);
    const hunk = git?.hunks?.find(h => h.count ? i >= h.at && i < h.at + h.count : i === Math.max(h.at - 1, 0));
    if (hunk && code.has(shownFile)) {
      const lost = hunk.old.length, now = hunk.count;
      const undo = Object.assign(document.createElement('button'), { className: 'revert', onclick: () => revert(shownFile, hunk) });
      undo.title = undo.ariaLabel = !lost ? `Remove ${now === 1 ? 'this added line' : `these ${now} added lines`} (${keys('⌘Z')} brings ${now === 1 ? 'it' : 'them'} back)`
        : !now ? `Bring back ${lost === 1 ? 'the deleted line' : `${lost} deleted lines`}`
        : `Revert ${now === 1 ? 'this line' : `these ${now} lines`} to the last commit (${keys('⌘Z')} undoes)`;
      row.prepend(undo);
    }
    if (git) {
      const n = i + 1;
      row.classList.toggle('git-added', git.added.includes(n));
      row.classList.toggle('git-changed', git.changed.includes(n));
      row.classList.toggle('git-deleted', git.deleted.includes(n) || (n === 1 && git.deleted.includes(0)));
    }
    return row;
  });
  for (const old of $('source').querySelectorAll(':scope > div')) old.remove();  // the textarea stays, with its focus and undo
  $('source').prepend(...rows);
  placeEditor();
  if (!draft) showTrials();
  else drawnTrials = JSON.stringify(current());  // the slider values aren't painted over typed text
  colorCode();
  if (!scroll) return;
  const target = $('source').querySelector(scroll);
  $('source').scrollTo({ left: 0, top: target ? target.offsetTop - $('source').offsetTop - $('source').clientHeight / 3 : 0 });
}

// near: the number of the line, from 0, when it is known; then it is scrolled to again too
function showCode(file, line, near) {
  if (file === shownFile && line === shownLine && near === undefined) return;
  shownNear = near === undefined ? undefined : [line, near];
  [shownFile, shownLine] = [file, line];
  drawCode('.on');
}

// a size's `var field: Double = value` line, found by the server (Code2CADCore's SizePlaces), with what the last commit had
function placeOf(key) {
  const place = view.places[key];
  return place && { file: place.file, line: place.line, column: place.column, text: place.text, old: place.old, committed: place.committed };
}

// a value in the code as a number, true is 1; and a number as the code has it, true or false where one of those was
const sizeNumber = text => ({ true: 1, false: 0 })[text] ?? Number(text);
const sizeText = (value, old) => old === 'true' || old === 'false' ? String(value !== 0) : String(Number(value.toFixed(6)));

// slider values that the Swift files don't have yet
function unsaved() {
  return Object.entries(current()).flatMap(([key, value]) => {
    const place = placeOf(key);
    return place && sizeNumber(place.old) !== value ? [{ ...place, new: sizeText(value, place.old) }] : [];
  });
}

function showSizeCode(key) {
  const place = placeOf(key);
  if (place) showCode(place.file, place.text);
}

// puts the slider values in the shown code, the file still has its own number
let drawnTrials;
// ---- the whole file, typed in a textarea over the painted lines: always there, like Xcode

const drafts = new Map(); // file name: { base: the file when typing started, text }
let typingAt = null; // the caret, kept when the text is set again
let typed = false; // the textarea's own ⌘Z has typing to undo; otherwise ⌘Z steps through the saved changes
let saveFailed = false;
const editor = Object.assign(document.createElement('textarea'), { id: 'editor', spellcheck: false, wrap: 'off', ariaLabel: 'Code' });
editor.setAttribute('autocapitalize', 'off');
editor.setAttribute('autocomplete', 'off');
editor.setAttribute('autocorrect', 'off');
// what fits at the caret comes from the server (Code2CADCore's Completion), which reads the LetCAD library and the model's files
const typing = codeEditing.attach(editor, {
  complete: (text, caret) => post('/complete', { file: editor.dataset.file ?? '', text, caret }).then(r => r.ok ? r.json() : null),
});

function showBar() {
  const draft = code.has(shownFile) && drafts.has(shownFile);
  $('code-bar').hidden = !draft;
  if (!draft) saveFailed = false;
  $('code-bar').querySelector('span').textContent = saveFailed ? 'Not saved, see the message above' : keys('Not saved, ⌘S or click away to save');
}
function placeEditor() {
  showBar();
  if (!code.has(shownFile)) { typing.reset(); return editor.remove(); }  // read-only files
  const text = drafts.get(shownFile)?.text ?? code.get(shownFile);
  const sameFile = editor.dataset.file === shownFile;
  if (!sameFile || editor.value !== text) {
    editor.value = text;  // also empties the textarea's own undo
    typed = false;
    typing.reset();
  }
  editor.dataset.file = shownFile;
  sizeEditor();
  if (!editor.isConnected) $('source').append(editor);
  if (typingAt && sameFile && document.activeElement !== editor) editor.focus({ preventScroll: true });
  if (typingAt && sameFile && (editor.selectionStart !== typingAt[0] || editor.selectionEnd !== typingAt[1])) editor.setSelectionRange(...typingAt);
}
function sizeEditor() {
  const lines = editor.value.split('\n');
  editor.style.setProperty('--rows', lines.length);
  editor.style.setProperty('--cols', Math.max(...lines.map(l => l.length)) + 2);
}
// only the lines are painted again, so the textarea keeps its caret
function repaint() {
  const rows = editor.value.trimEnd().split('\n').map((text, i) => {
    const row = document.createElement('div');
    row.innerHTML = paint(text, i);
    return row;
  });
  for (const old of $('source').querySelectorAll(':scope > div')) old.remove();
  $('source').prepend(...rows);
  sizeEditor();
}
editor.addEventListener('input', () => {
  typed = true;
  const file = editor.dataset.file, base = drafts.get(file)?.base ?? code.get(file);
  if (editor.value === base) drafts.delete(file); else drafts.set(file, { base, text: editor.value });
  repaint();
  colorCode();
  const tab = [...$('files').children].find(b => b.dataset.file === file);
  tab?.classList.toggle('unsaved', drafts.has(file));
  showBar();
  sketch(true);
});
editor.addEventListener('keydown', e => {
  if (!(e.metaKey || e.ctrlKey) || e.altKey) return;
  const key = e.key.toLowerCase();
  if (key === 's') { e.preventDefault(); saveDraft(); }
  else if (key === 'z' && !typed && !drafts.has(editor.dataset.file)) {  // nothing typed to undo: the saved changes, like elsewhere
    e.preventDefault();
    steps = steps.then(() => stepHistory(!e.shiftKey));
  }
});
// a click on a number, with nothing typed in the file, opens it with its slider as before
editor.addEventListener('click', e => {
  if (e.shiftKey || e.metaKey || e.ctrlKey || e.altKey || e.detail > 1 || editor.selectionStart !== editor.selectionEnd || drafts.has(editor.dataset.file)) return;
  const lines = editor.value.slice(0, editor.selectionStart).split('\n');
  const column = lines.at(-1).length;
  const row = $('source').children[lines.length - 1];
  const number = [...(row?.querySelectorAll('var') ?? [])].find(v => {
    const at = Number(v.dataset.column);
    return column >= at && column <= at + (v.dataset.file ?? v.textContent).length;
  });
  const color = [...(row?.querySelectorAll('q.color') ?? [])].find(q => {
    const at = Number(q.dataset.column);
    return column >= at - 1 && column <= at + 7;
  });
  if (color) return pickCodeColor(color, Number(lines.length - 1));
  if (!number) return;
  typingAt = null;
  editor.remove();  // the number's own field takes the click; the textarea comes back when it closes
  editNumber(number);
});

// a colour in the code, changed with the system's picker: shown while picking, saved when it closes
function pickCodeColor(q, line) {
  const file = shownFile, column = Number(q.dataset.column), old = q.dataset.value;
  const mark = codeColors.find(c => c.file === file && c.line === line && c.column === column);
  const input = Object.assign(document.createElement('input'), { type: 'color', value: old.toLowerCase(), ariaLabel: 'Colour' });
  const chip = q.querySelector('b').getBoundingClientRect();
  input.style.cssText = `position:fixed;left:${chip.left}px;top:${chip.bottom}px;width:1px;height:1px;opacity:0;border:0;padding:0`;
  document.body.append(input);
  const cased = v => old === old.toUpperCase() ? v.toUpperCase() : v.toLowerCase();
  const show = v => {
    q.querySelector('b').style.background = v;
    if (mark) { choosing ??= { old }; mark.value = cased(v); paintColors(); }
  };
  input.oninput = () => show(input.value);
  let done = false;
  const finish = async () => {
    if (done) return;
    done = true;
    input.remove();
    choosing = undefined;
    const value = cased(input.value);
    if (value === old) { if (mark) { mark.value = old; paintColors(); } return; }
    notice = '';
    const edit = { file, line, column, old, new: value };
    if (await saveNumbers([edit])) keepHistory([...history.undo, [edit]], []);
    else { if (mark) { mark.value = old; paintColors(); } show(old); }
    drawCode();
  };
  input.onchange = finish;
  input.onblur = () => setTimeout(finish, 0);
  setTimeout(() => addEventListener('pointerdown', finish, { once: true, capture: true }));  // the picker closed without a change
  try { input.showPicker(); } catch { input.click(); }
}

async function saveDraft(file = shownFile) {
  const draft = drafts.get(file);
  if (!draft) return true;
  notice = '';
  const reply = await post('/text', { file, old: draft.base, new: draft.text }).catch(() => undefined);
  if (!reply?.ok) {
    notice = !reply ? "Not saved, the builder isn't running" : reply.status === 409 ? `Not saved, ${file} changed on disk since you started typing: copy your text, then Discard` : 'Not saved, restart the viewer first';
    saveFailed = true;
    showBar();
    return false;
  }
  if (drafts.get(file) === draft) drafts.delete(file);  // unless typed into meanwhile
  if (!drafts.size) typedShown = false;  // the build that is coming has them
  code.set(file, draft.text);
  drawCode();
  return true;
}
// clicking anywhere else saves, except the bar's own buttons
editor.addEventListener('blur', e => {
  const file = editor.dataset.file;
  if (!editor.isConnected || $('code-bar').contains(e.relatedTarget) || !drafts.has(file)) return;
  saveDraft(file);
});
$('save-code').onclick = () => saveDraft();
$('discard-code').onclick = () => {
  drafts.delete(shownFile);
  drawCode();
  codeSteps.refresh();
  sketch(true);
  editor.focus({ preventScroll: true });
};
addEventListener('beforeunload', e => { if (drafts.size) e.preventDefault(); });

function showTrials() {
  drawnTrials = JSON.stringify(current());
  for (const place of unsaved()) {
    if (place.file !== shownFile) continue;
    const row = $('source').children[place.line];
    const number = row.querySelector(`:is(var, b)[data-column="${place.column}"]`);
    if (!number) continue;
    row.classList.add('trial');
    row.dataset.file = number.dataset.file = number.textContent;
    number.textContent = place.new;
  }
}

// ---- numbers in the code

// all of them or none
async function saveNumbers(edits) {
  const reply = await post('/numbers', edits).catch(() => undefined);
  if (!reply?.ok) {
    notice = !reply ? "Not saved, the builder isn't running" : reply.status === 409 ? 'Not saved, the code changed in the meantime' : 'Not saved, restart the viewer first';
    return false;
  }
  for (const edit of edits) {
    const lines = code.get(edit.file).split('\n');
    const line = lines[edit.line];
    lines[edit.line] = line.slice(0, edit.column) + edit.new + line.slice(edit.column + edit.old.length);
    code.set(edit.file, lines.join('\n'));
    for (const [key, i] of inputs) {
      const place = placeOf(key);
      if (place?.file === edit.file && place.line === edit.line) i.number.value = i.slider.value = sizeNumber(edit.new);
    }
  }
  sizeNames.values();
  return true;
}

// survives a page refresh, but not closing the page
let history = JSON.parse(sessionStorage.getItem('edits') ?? '{"undo":[],"redo":[]}');
function keepHistory(undo, redo) {
  history = { undo: undo.slice(-100), redo };
  sessionStorage.setItem('edits', JSON.stringify(history));
}

async function stepHistory(back) {
  const { undo, redo } = history;
  const edits = (back ? undo : redo).at(-1); // what was saved in one go
  if (!edits) return;
  notice = '';
  const saved = edits.renamed ? await stepRename(edits, back) : edits.lines
    ? await saveLines(back ? { ...edits, remove: edits.insert, insert: edits.remove } : edits)
    : await saveNumbers(back ? edits.map(e => ({ ...e, old: e.new, new: e.old })) : edits);
  if (!saved && !notice.includes('changed')) return; // can be tried again
  if (!saved) return back ? keepHistory(undo.slice(0, -1), redo) : keepHistory(undo, redo.slice(0, -1));
  if (back) keepHistory(undo.slice(0, -1), [...redo, edits]);
  else keepHistory([...undo, edits], redo.slice(0, -1));
  if (edits.renamed) return;
  if (edits.lines) { tester.undone(); [shownFile, shownLine] = [edits.file, undefined]; return; }  // the code comes back changed
  const at = edits.find(e => e.file === shownFile) ?? edits[0];
  [shownFile, shownLine] = [at.file, code.get(at.file).split('\n')[at.line]];
  drawCode('.on');
}

// lines put back as the last commit had them; one step of the history, like a saved number
async function saveLines(edit, done = 'reverted') {
  notice = '';
  const reply = await post('/lines', edit).catch(() => undefined);
  if (!reply?.ok) notice = `Not ${done}, ${!reply ? "the builder isn't running" : reply.status === 409 ? 'the code changed in the meantime' : 'restart the viewer first'}`;
  return !!reply?.ok;
}
async function revert(file, hunk) {
  notice = '';
  const edit = { lines: true, file, at: hunk.at, remove: code.get(file).split('\n').slice(hunk.at, hunk.at + hunk.count), insert: hunk.old };
  if (await saveLines(edit)) keepHistory([...history.undo, edit], []);
}

let steps = Promise.resolve(); // one at a time, even when the keys are pressed quickly
addEventListener('keydown', e => {
  if (!(e.metaKey || e.ctrlKey) || e.altKey || e.key.toLowerCase() !== 'z') return;
  if (e.target.matches('input:not([type=range], [type=checkbox], [type=color]), textarea')) return; // undoes the typing instead
  e.preventDefault();
  steps = steps.then(() => stepHistory(!e.shiftKey));
});

function editNumber(number) {
  const shown = number.textContent;
  const old = number.dataset.file ?? shown; // in the file
  const place = { file: shownFile, line: [...$('source').children].indexOf(number.closest('div')), column: Number(number.dataset.column), old };
  openNumber({
    place, shown, typed: number.closest('div').textContent.includes(': Double = '),
    put: input => number.replaceWith(input),
    back: (input, text) => { number.textContent = text; input.replaceWith(number); },
    naming: true,
  });
}

// a number of the code that isn't a size yet: a button under it to give it a name, there once the server says that it can have one
function codeName(place, input, done) {
  const pop = Object.assign(document.createElement('div'), { id: 'code-slider', hidden: true });
  const button = Object.assign(document.createElement('button'), { type: 'button', textContent: 'Create variable…', title: 'Gives this number a name and a slider, such as var rounding = 3' });
  pop.append(button);
  post('/name', place).then(async reply => { if (reply.ok && pop.isConnected) { pop.look = await reply.json(); pop.hidden = false; put(); } }).catch(() => {});
  pop.addEventListener('pointerdown', () => { pop.held = true; }, true);
  button.onclick = async () => { const at = input.getBoundingClientRect(); await done(); nameNumber(place, pop.look, at); };
  pop.follow = () => {};
  const put = () => {
    const at = input.getBoundingClientRect();
    Object.assign(pop.style, { left: `${Math.max(8, Math.min(at.left - 8, innerWidth - pop.offsetWidth - 8))}px`, top: `${at.bottom + 6}px` });
  };
  const release = e => { if (!pop.contains(e.target)) pop.held = false; };
  addEventListener('pointerup', release, true);
  $('source').addEventListener('scroll', put);
  pop.close = () => { pop.remove(); removeEventListener('pointerup', release, true); $('source').removeEventListener('scroll', put); };
  document.body.append(pop);
  return pop;
}

// asks for the name, and whether the same number elsewhere in the struct is the same size
async function nameNumber(place, look, at) {
  const element = (tag, props, ...children) => { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; };
  const reply = await post('/name', place).catch(() => undefined);  // as it is now, if another number was typed first
  if (reply?.ok) look = await reply.json();
  const input = element('input', { value: look.name, ariaLabel: 'Name', spellcheck: false, autocapitalize: 'off' });
  const slider = element('input', { type: 'checkbox', checked: Number(place.old) !== 0 }), problem = element('p', { className: 'bad', role: 'status', hidden: true });
  const others = look.others.map(o => ({ place: o.place, box: element('input', { type: 'checkbox' }), text: o.text }));
  const create = element('button', { type: 'submit' });
  const form = element('form', { id: 'name-it', ariaLabel: 'Create variable' },
    element('div', {}, input, element('label', { title: 'A variable, with a slider. Without it, a constant: a let' }, slider, ' Slider'), create),
    ...(look.known.length ? [element('div', {}, element('span', { textContent: `Or is it ${look.owner}’s` }), ...look.known.map(name => element('button', { type: 'button', textContent: name, onclick() { input.value = name; known(); input.focus(); } })))] : []),
    ...(others.length ? [element('fieldset', {}, element('legend', { textContent: 'Is it the same size here?' }),
      ...others.map(o => element('label', {}, o.box, element('small', { textContent: o.place.line + 1 }), element('code', { textContent: o.text, title: o.text }))))] : []), problem);
  const known = () => {
    const used = slider.closest('label').hidden = look.known.includes(input.value.trim());
    create.textContent = used ? 'Use it' : slider.checked ? 'Create variable' : 'Create constant';
  };
  const close = () => { form.remove(); removeEventListener('pointerdown', outside, true); };
  const outside = e => { if (!form.contains(e.target)) close(); };
  form.onkeydown = e => { if (e.key === 'Escape') { e.stopPropagation(); close(); } };
  input.oninput = slider.onchange = known;
  let busy = false;
  form.onsubmit = async e => {
    e.preventDefault();
    if (busy) return;
    busy = true;
    const wrong = await writeShape('/name', { ...place, name: input.value.trim(), slider: slider.checked && !look.known.includes(input.value.trim()), also: others.filter(o => o.box.checked).map(o => o.place) });
    busy = false;
    if (!wrong) return close();
    [problem.textContent, problem.hidden] = [wrong, false];
  };
  known();
  document.querySelector('#name-it')?.remove();
  document.body.append(form);
  Object.assign(form.style, { left: `${Math.max(8, Math.min(at.left - 8, innerWidth - form.offsetWidth - 8))}px`, top: `${Math.max(8, Math.min(at.bottom + 6, innerHeight - form.offsetHeight - 8))}px` });
  addEventListener('pointerdown', outside, true);
  input.select();
}

// a number of the code, typed in a field that `put` places and `back` takes away, with the text to show in its place.
// place: { file, line, column, old }, old as the file has it; typed: it says it is a Double; follow is told what is typed
function openNumber({ place, shown, typed, put, back, follow, naming }) {
  const { old } = place;
  const input = Object.assign(document.createElement('input'), { value: shown, inputMode: 'decimal', ariaLabel: `New value for ${shown}` });
  const fit = () => { input.style.width = `${input.value.length + 2}ch`; follow?.(input.value); if (trying) sketch(true); };
  const key = [...inputs.keys()].find(k => { const p = placeOf(k); return p?.file === place.file && p.line === place.line; });
  const size = key && inputs.get(key);
  const pop = !size && naming ? codeName({ file: place.file, line: place.line, column: place.column }, input, () => close(input.value !== shown)) : !size || size.box ? null : size.choices ? codeChoices(size, input, () => fit()) : codeSlider(size, input, () => fit());
  let open = true;
  editing = true;
  notice = '';
  const written = () => {
    const text = input.value.trim().replace(',', '.');
    return old.includes('.') && /^\d+$/.test(text) && !typed ? text + '.0' : text; // else Swift may divide whole numbers
  };
  const isNumber = text => (size?.whole ? /^\d{1,6}$/ : /^\d{1,6}(\.\d{1,6})?$/).test(text);
  // the file with the number as it is now, for the preview; a size's slider that has it already shows it itself
  const attempt = () => {
    const text = written(), lines = code.get(place.file)?.split('\n');
    if (!lines || text === old || !isNumber(text) || (size && Number(size.number.value) === Number(text))) return;
    const line = lines[place.line];
    lines[place.line] = line.slice(0, place.column) + text + line.slice(place.column + old.length);
    return { file: place.file, text: lines.join('\n') };
  };
  const close = async keep => {
    if (!open) return;
    open = false;
    trying = undefined;
    typedShown = false;
    pop?.close(keep);
    if (pop) removeEventListener('pointerdown', outside, true);
    const text = written();
    const change = keep && text !== old;
    const valid = isNumber(text);
    if (!change || !valid) sketch(true);  // back to the code as it is
    back(input, change && valid ? text : shown);
    editing = false;
    if (change && !valid) notice = `"${input.value}" is not a positive ${size?.whole ? 'whole ' : ''}number, the code still says ${old}`;
    if (change && valid) {
      const edit = { ...place, new: text };
      const line = () => code.get(place.file).split('\n')[place.line], before = line();
      const highlit = shownFile === place.file && before.trim() === shownLine;
      if (await saveNumbers([edit])) keepHistory([...history.undo, [edit]], []);
      if (highlit) { shownLine = line().trim(); shownNear = [shownLine, place.line]; }  // the same line, as it is now
      drawLater = true;
    }
    if (drawLater || !editor.isConnected) { drawLater = false; drawCode(); }
  };
  input.oninput = () => { fit(); pop?.follow(); };
  const inside = e => pop && (pop.held || pop.contains(e.relatedTarget));  // Safari doesn't focus a slider that is pressed
  input.onblur = e => { if (!inside(e)) close(input.value !== shown); }; // Enter also saves an unchanged slider value
  const outside = e => { if (!pop.contains(e.target) && e.target !== input) close(input.value !== shown); };  // focus alone misses some clicks
  if (pop) addEventListener('pointerdown', outside, true);
  pop?.addEventListener('keydown', e => { if (e.key === 'Escape' || e.key === 'Enter') close(e.key === 'Enter'); });
  pop?.addEventListener('focusout', e => { if (e.relatedTarget !== input && !inside(e)) close(input.value !== shown); });
  input.onkeydown = e => {
    if (e.key === 'Enter') close(true);
    if (e.key === 'Escape') close(false);
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return;
    e.preventDefault();
    const digits = input.value.split(/[.,]/)[1]?.length ?? 0; // one step of the last digit
    const next = Number(input.value.replace(',', '.')) + (e.key === 'ArrowUp' ? 1 : -1) * 10 ** -digits;
    if (next >= 0) input.value = next.toFixed(digits);
    fit();
    pop?.follow();
  };
  put(input);
  fit();
  trying = attempt;
  input.select();
}
// a size's slider under its number in the code: dragging tries the value like the panel's slider, closing saves it to the code
function codeSlider(size, input, fit) {
  const pop = Object.assign(document.createElement('div'), { id: 'code-slider' });
  const range = size.slider.cloneNode();
  range.value = size.slider.value;
  const was = size.number.value;  // the slider rounds to its step, the number doesn't
  const end = text => Object.assign(document.createElement('small'), { textContent: text });
  pop.append(end(range.min), range, end(range.max));
  const send = type => size.slider.dispatchEvent(new Event(type));
  range.oninput = () => { input.value = size.slider.value = range.value; fit(); send('input'); };
  range.onchange = () => send('change');
  pop.addEventListener('pointerdown', () => { pop.held = true; }, true);
  const release = () => { if (!pop.held) return; pop.held = false; input.focus(); };
  addEventListener('pointerup', release, true);
  addEventListener('pointercancel', release, true);
  pop.follow = () => {
    const n = Number(input.value.replace(',', '.'));
    if (Number.isFinite(n)) range.value = n;
  };
  const place = () => {
    const at = input.getBoundingClientRect();
    Object.assign(pop.style, { left: `${Math.max(8, Math.min(at.left - 8, innerWidth - pop.offsetWidth - 8))}px`, top: `${at.bottom + 6}px` });
  };
  $('source').addEventListener('scroll', place);
  pop.close = keep => {
    pop.remove();
    removeEventListener('pointerup', release, true);
    removeEventListener('pointercancel', release, true);
    $('source').removeEventListener('scroll', place);
    if (!keep && size.number.value !== was) { size.number.value = size.slider.value = was; mark(); changed(); }  // Escape takes the try back
  };
  document.body.append(pop);
  requestAnimationFrame(place);
  return pop;
}

// a size's choices under its number in the code: a click tries the value, closing saves it to the code
function codeChoices(size, input, fit) {
  const pop = Object.assign(document.createElement('div'), { id: 'code-slider', className: 'segments' });
  const was = size.number.value;
  const draw = () => [...pop.children].forEach(b => b.setAttribute('aria-checked', Number(b.textContent) === Number(input.value.replace(',', '.'))));
  for (const c of size.choices) {
    const b = Object.assign(document.createElement('button'), { type: 'button', textContent: choiceText(c), tabIndex: -1 });
    b.setAttribute('role', 'radio');
    b.onclick = () => {
      input.value = choiceText(c);
      fit();
      draw();
      edited = true;
      size.number.value = size.slider.value = c;
      mark();
      changed();
      input.focus();
    };
    pop.append(b);
  }
  pop.addEventListener('pointerdown', e => e.preventDefault());  // keeps the focus in the number
  pop.follow = draw;
  const place = () => {
    const at = input.getBoundingClientRect();
    Object.assign(pop.style, { left: `${Math.max(8, Math.min(at.left - 8, innerWidth - pop.offsetWidth - 8))}px`, top: `${at.bottom + 6}px` });
  };
  $('source').addEventListener('scroll', place);
  pop.close = keep => {
    pop.remove();
    $('source').removeEventListener('scroll', place);
    if (!keep && size.number.value !== was) { size.number.value = size.slider.value = was; mark(); changed(); }  // Escape takes the try back
  };
  draw();
  document.body.append(pop);
  requestAnimationFrame(place);
  return pop;
}

$('source').addEventListener('click', e => { if (e.target.tagName === 'VAR' && code.has(shownFile)) editNumber(e.target); });
$('source').addEventListener('keydown', e => {
  if (e.key !== 'Enter' || e.target.tagName !== 'VAR') return;
  e.preventDefault();
  editNumber(e.target);
});

function markError(error) {
  const found = error?.match(/^(\w+\.swift), line (\d+):/);
  const next = found && [found[1], Number(found[2])];
  if (String(next ?? '') === String(wrong ?? '')) return;
  wrong = next;
  if (wrong && code.has(wrong[0])) shownFile = wrong[0];
  drawCode(wrong && '.wrong');
}

function toggleCode(on) {
  document.body.classList.toggle('no-code', !on);
  const button = $('toggle-code'), focused = document.activeElement === button;
  (on ? $('code') : document.querySelector('main')).prepend(button);  // in the corner of the code, or of the view once the code is hidden
  if (focused) button.focus();  // moving it drops the focus
  button.title = on ? 'Hide code' : 'Show code';
  button.setAttribute('aria-label', button.title);
  button.setAttribute('aria-expanded', on);
  localStorage.setItem('code', on ? 'on' : 'off');
}
$('toggle-code').onclick = () => toggleCode(document.body.classList.contains('no-code'));
toggleCode(localStorage.getItem('code') !== 'off');

function toggleSide(on) {
  document.body.classList.toggle('no-side', !on);
  const button = $('toggle-side'), focused = document.activeElement === button;
  if (on) $('project').append(button); else document.querySelector('main').prepend(button);
  if (focused) button.focus();
  button.title = on ? 'Hide left panel' : 'Show left panel';
  button.setAttribute('aria-label', button.title);
  button.setAttribute('aria-expanded', on);
  localStorage.setItem('code2cad.side-panel', on ? 'on' : 'off');
}
$('toggle-side').onclick = () => toggleSide(document.body.classList.contains('no-side'));
toggleSide(localStorage.getItem('code2cad.side-panel') !== 'off');

// drag the code pane's edge: its width side by side, its height when stacked under the view
const grip = $('code-grip'), stacked = () => matchMedia('(max-width: 1250px)').matches;
const codeSize = (key, px) => document.body.style.setProperty(`--code-${key}`, px ? `${px}px` : null);
for (const key of ['width', 'height']) codeSize(key, +localStorage.getItem(`code2cad.code-${key}`));
grip.onpointerdown = down => {
  grip.setPointerCapture(down.pointerId);
  document.body.classList.add('resizing');
  document.body.classList.toggle('stacked', stacked());
};
grip.onpointermove = move => {
  if (!grip.hasPointerCapture(move.pointerId)) return;
  const [key, px] = stacked()
    ? ['height', Math.min(Math.max(innerHeight - move.clientY, 120), innerHeight - 200)]
    : ['width', Math.min(Math.max(innerWidth - move.clientX, 280), innerWidth - $('side').offsetWidth - 320)];
  codeSize(key, Math.round(px));
  localStorage.setItem(`code2cad.code-${key}`, Math.round(px));
};
grip.onpointerup = grip.onpointercancel = () => document.body.classList.remove('resizing', 'stacked');
grip.ondblclick = () => {
  const key = stacked() ? 'height' : 'width';
  codeSize(key, 0);
  localStorage.removeItem(`code2cad.code-${key}`);
};

// ---- tools

const eye = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/><path class="slash" d="M4 20 20 4"/></svg>';
const fadeRow = $('see-through'); // kept at the foot of the layer card, which is redrawn
const target = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="7"/><circle class="dot" cx="12" cy="12" r="1.5"/><path d="M12 2v5M12 17v5M2 12h5M17 12h5"/></svg>';
let drawnLayers;
let unfolded; // whether the parts for reference are listed, once that was chosen
// the layer list, title and camera buttons, kept when only sizes change
function makeLayers(report) {
  const now = JSON.stringify([report.title, report.layers, report.views]);
  if (now === drawnLayers) return;
  drawnLayers = now;
  document.title = $('title').textContent = report.title;
  const old = new Map(groups.map(g => [g.label, g]));
  groups = report.layers.map(l => ({ ...l, on: old.get(l.label)?.on ?? l.visible, clear: old.get(l.label)?.clear ?? 0 }));
  shownFile ??= groups.find(g => g.file)?.file;
  const rows = Object.assign(document.createElement('div'), { id: 'rows' });
  for (const printed of [true, false]) {
    const list = groups.filter(g => g.printed === printed), section = document.createElement('section');
    rows.append(section);
    if (!printed && list.length) {
      const title = document.createElement('h2'), fold = Object.assign(document.createElement('button'), { type: 'button', title: 'Only shown, not made: bought or existing parts, .ghost() in the code', innerHTML: `<svg viewBox="0 0 10 10" aria-hidden="true"><path d="M3 1.5 7 5 3 8.5"/></svg>Reference<small>${list.length}</small>` });
      const draw = () => {
        const open = unfolded ?? groups.length <= 8;  // folded at first in a long list
        fold.setAttribute('aria-expanded', open);
        section.classList.toggle('folded', !open);
      };
      fold.onclick = () => { unfolded = fold.getAttribute('aria-expanded') !== 'true'; draw(); };
      draw();
      title.append(fold);
      section.append(title);
    }
    for (const g of list) {
      const row = Object.assign(document.createElement('div'), { className: 'layer' });
      const show = Object.assign(document.createElement('button'), { className: 'eye', innerHTML: eye });
      const draw = () => {
        show.setAttribute('aria-pressed', g.on);
        show.title = g.on ? 'Hide' : 'Show';
        row.classList.toggle('off', !g.on);
      };
      show.setAttribute('aria-label', `Show ${g.label}`);
      show.onclick = () => { g.on = !g.on; draw(); arrange(); };
      draw();
      const swatch = Object.assign(document.createElement('div'), { className: 'swatch' });
      swatch.style.background = `#${g.color.toString(16).padStart(6, '0')}`;
      g.picker = Object.assign(document.createElement('input'), { type: 'color', hidden: true, ariaLabel: `${g.label}, colour` });
      g.picker.oninput = () => pickColor(g, g.picker.value, false);
      g.picker.onchange = g.picker.onblur = () => { if (choosing) pickColor(g, g.picker.value, true); };
      swatch.append(g.picker);
      g.swatch = swatch;
      g.slider = Object.assign(document.createElement('input'), { className: 'see', type: 'range', min: 0, max: 1, step: 0.01, value: 1 - g.clear, title: 'Opacity', ariaLabel: `${g.label}, opacity` });
      g.slider.oninput = () => { g.clear = 1 - Number(g.slider.value); drawSelection(); };
      g.alone = Object.assign(document.createElement('button'), { className: 'alone', innerHTML: target, ariaLabel: `Isolate ${g.label}` });
      g.alone.onclick = () => isolate({ layer: g.label });
      const name = Object.assign(document.createElement('span'), { textContent: g.label, title: g.label });
      name.ondblclick = () => {
        const mine = pieces.filter(p => p.group === g), at = name.getBoundingClientRect();
        if (mine.length === 1) renamer.open(mine[0].name, at);
        else renamer.tell('Several parts are in this row. To rename one, right-click it on the model', at);
      };
      // selected as on the model, for its code or the Delete key
      name.onclick = () => {
        const mine = pieces.filter(p => p.group === g);
        if (mine.length !== 1) return;
        select(mine[0].name);
        showPart(mine[0].name, g);
      };
      row.oncontextmenu = e => {
        const mine = pieces.filter(p => p.group === g);
        if (mine.length !== 1) return;
        e.preventDefault();
        openMenu(mine[0].name, e);
      };
      row.append(swatch, name, g.slider, g.alone, show);
      g.row = row;
      row.dataset.label = g.label;
      section.append(row);
    }
  }
  $('layers').replaceChildren(Object.assign(document.createElement('h2'), { textContent: 'Parts' }), rows, fadeRow, addButton);
  codeSteps.draw();
  drawIsolation();
  // views along an axis name a cube face, the first is the home button, the rest stay buttons
  cubeLabels = ['Right', 'Left', 'Top', 'Bottom', 'Front', 'Back'];
  const loose = report.views.filter((v, n) => {
    const d = new THREE.Vector3(...v.direction).normalize();
    const face = cubeFaces.findIndex(f => f.dot(d) > 0.99);
    if (face >= 0) cubeLabels[face] = v.label;
    return face < 0 && n > 0;
  });
  if (report.views[0]) homeView = new THREE.Vector3(...report.views[0].direction);
  $('home').title = `Back to ${report.views[0]?.label ?? 'the first view'}`;
  paintCube();
  $('views').replaceChildren(...loose.map(v => Object.assign(document.createElement('button'), {
    textContent: v.label, onclick: () => turnTo(new THREE.Vector3(...v.direction)),
  })));
}

$('opacity').oninput = () => {
  for (const g of groups.filter(g => g.printed)) {
    g.slider.value = $('opacity').value;
    g.clear = 1 - Number(g.slider.value);
  }
  drawSelection();
};
$('cut').oninput = $('axis').onchange = arrange;

// the cut's segmented control keeps a value like the select it replaces
let cutAxis = 'x';
Object.defineProperty($('axis'), 'value', { get: () => $('cut-tool').hidden ? '' : cutAxis });
for (const button of $('axis').querySelectorAll('button')) button.onclick = () => {
  if (cutAxis === button.dataset.axis) flipped = !flipped;  // the chosen cut again shows the other side
  cutAxis = button.dataset.axis;
  for (const b of $('axis').querySelectorAll('button')) b.setAttribute('aria-checked', b === button);
  $('axis').dispatchEvent(new Event('change'));
};

// the folders of the package, to switch model: the start page takes the port, compiles the other one and becomes its viewer,
// while this page stays and then shows the new model
let switching = false;
let modelFolder = '', topFolder = '', topPath = '';
const others = new Map(); // files outside the model, by path: read-only
async function drawFolders() {
  const { current, top, changes } = await (await fetch('/folders')).json();
  if (!top) return;
  modelFolder = current;
  topFolder = top.name;
  topPath = top.path;
  $('side-files').replaceChildren(folderTree({ ...top, children: [top] , files: [] }, { current, folder: switchTo, file: openFile }));
  markGit(changes);
  offer('files');
}
// uncommitted files, and the folders they're in, marked in the tree
const gitNames = { M: 'Changed', A: 'Added', U: 'Not in git yet', D: 'Deleted' };
function markGit(changes) {
  const paths = Object.keys(changes ?? {});
  for (const node of $('side-files').querySelectorAll('[data-path]')) {
    const path = node.dataset.path;
    const letter = changes?.[path] ?? (paths.some(p => p.startsWith(path + '/')) ? '•' : null);
    if (letter) node.dataset.git = letter; else delete node.dataset.git;
    if (node.classList.contains('file')) node.title = letter && letter !== '•' ? `${path}, ${gitNames[letter] ?? letter}` : path;
  }
}
async function refreshGit() {
  if (sideButton('files').hidden || switching) return;
  const reply = await fetch('/folders').catch(() => undefined);
  if (reply?.ok) markGit((await reply.json()).changes);
}

// the model's own files in their tab, others read-only, another model's after switching to it
async function openFile(path, folder) {
  toggleCode(true);
  const name = path.slice(path.lastIndexOf('/') + 1);
  const inside = path.slice(0, path.lastIndexOf('/')) === modelFolder;
  while (inside && !code.size) await new Promise(r => setTimeout(r, 100));  // just opened, the code is on its way
  if (inside && code.has(name)) return showCode(name);
  if (folder?.model && folder.path !== modelFolder) return switchTo(folder, path);
  const reply = await fetch('/file?path=' + encodeURIComponent(path));
  if (!reply.ok) return;
  const top = topFolder;
  others.clear();
  others.set(path, { text: await reply.text(), label: path.includes(`/${top}/`) ? path.slice(path.indexOf(`/${top}/`) + top.length + 2) : name });
  showCode(path);
}
function markTreeFile() {
  for (const b of $('side-files').querySelectorAll('.file')) {
    const on = b.dataset.path === shownFile || b.dataset.path === `${modelFolder}/${shownFile}`;
    on ? b.setAttribute('aria-current', 'true') : b.removeAttribute('aria-current');
  }
}
async function switchTo(folder, file) {
  if (switching || folder.path === modelFolder) return;
  if (unsaved().length && !confirm('Sizes not saved to code will be lost. Open another model?')) return;
  switching = true;
  notice = '';
  clearTimeout(writeTimer);
  freeze(true);
  loading(`Opening ${folder.name}…`);
  drawSteps();
  $('status').className = 'busy';
  $('status').textContent = `Opening ${folder.name}…`;
  await steps;
  for (const name of [...drafts.keys()]) if (!(await saveDraft(name))) return stay();  // its message says why
  while (busy) await new Promise(r => setTimeout(r, 50));  // a poll under way would draw the old model again
  loading(`Opening ${folder.name}…`);
  const reply = await post('/open', { path: folder.path }).catch(() => undefined);
  if (!reply?.ok) {
    notice = `Can't open ${folder.name}${!reply ? ", the builder isn't running" : reply.status === 400 ? '' : `: ${await reply.text()}`}`;
    return stay();
  }
  const { name = folder.name, same } = await reply.json();  // a folder above models opens one of them
  if (same) { stay(); return drawFolders(); }  // the model shown, in a tree that starts at the folder
  message([['note', 'The first time a project is opened takes some seconds, or a few minutes after an update of Studio.']]);
  const error = await opened(modelFolder);
  if (error) {  // it doesn't compile: the start page has the port, so it is asked for the model that was open
    notice = `Can't open ${folder.name}: ${error}`;
    message([['bad', notice]]);
    loading('Going back to the open model…');
    if (!(await post('/launch/open', { path: modelFolder, top: topPath }).catch(() => undefined))?.ok || await opened()) return location.reload();
    if (isolated) post('/focus', { parts: pieces.filter(seen).map(p => p.name) });
    return stay();
  }
  forget();
  $('title').textContent = name;
  stay();
  await drawFolders();
  if (file) openFile(file);
}
// the Open menu: the Mac's folder picker, asked by the server, and the projects opened before
function showOpenMenu(on) {
  $('open-menu').hidden = !on;
  $('open').setAttribute('aria-expanded', on);
}
$('open').onclick = async () => {
  if (!$('open-menu').hidden) return showOpenMenu(false);
  const at = $('open').getBoundingClientRect(), menu = $('open-menu');
  $('open-recent').replaceChildren();
  showOpenMenu(true);
  menu.style.left = `${Math.max(8, Math.min(at.left, innerWidth - menu.offsetWidth - 8))}px`;
  menu.style.top = `${at.bottom + 4}px`;
  $('open-folder').focus();
  const reply = await fetch('/recent').catch(() => undefined);
  const recent = reply?.ok ? await reply.json() : [];
  if (!recent.length) return;
  $('open-recent').replaceChildren(Object.assign(document.createElement('strong'), { textContent: 'Recent' }), ...recent.map(p => {
    const button = Object.assign(document.createElement('button'), { title: p.path, onclick: () => { showOpenMenu(false); switchTo(p); } });
    button.setAttribute('role', 'menuitem');
    // the path is cut at its start when it's long, its end tells projects apart; the marks keep its slashes in place
    button.append(thumbnail(p.path), Object.assign(document.createElement('span'), { textContent: p.name }),
      Object.assign(document.createElement('span'), { textContent: `\u200e${p.path.slice(0, p.path.lastIndexOf('/')) || '/'}\u200e`, className: 'where' }));
    return button;
  }));
};
for (const key of document.querySelectorAll('kbd')) key.textContent = keys(key.textContent);
if (!isMac) {
  $('reveal').querySelector('span').textContent = 'Show in the file manager';
  $('open-folder').setAttribute('aria-keyshortcuts', 'Control+O');
}
// a new project or an example is chosen on the start page, which takes the viewer's place
$('open-start').onclick = async () => {
  showOpenMenu(false);
  if (switching || unsaved().length && !confirm('Sizes not saved to code will be lost. Leave this model?')) return;
  switching = true;
  notice = '';
  clearTimeout(writeTimer);
  freeze(true);
  await steps;
  for (const name of [...drafts.keys()]) if (!(await saveDraft(name))) return stay();
  if (!(await post('/open/start', {}).catch(() => undefined))?.ok) {
    notice = 'Restart the viewer to go to the start page';
    return stay();
  }
  while (!(await fetch('/launch').catch(() => undefined))?.ok) await new Promise(r => setTimeout(r, 200));
  location.reload();
};
let askingFolder = false;
async function chooseFolder() {
  showOpenMenu(false);
  if (switching || askingFolder) return;
  askingFolder = true;
  const reply = await post('/open/choose', {}).catch(() => undefined);
  askingFolder = false;
  if (!reply?.ok) {
    notice = !reply ? "Can't open a folder, the builder isn't running" : 'Restart the viewer to open a folder';
    return poll();
  }
  const { path, problem } = await reply.json();
  if (problem) { notice = problem; return poll(); }
  if (path) switchTo({ path: path.replace(/(.)\/$/, '$1'), name: path.split('/').filter(Boolean).pop() ?? '/' });
}
$('open-folder').onclick = chooseFolder;
addEventListener('keydown', e => {
  if (!(isMac ? e.metaKey && !e.ctrlKey : e.ctrlKey) || e.altKey || e.shiftKey || e.key.toLowerCase() !== 'o') return;
  e.preventDefault();
  if (!e.repeat) chooseFolder();
});
// the page follows the viewer on its port again, showing the same model or a new one
function stay() {
  switching = false;
  freeze(false);
  poll();
}
function freeze(on) {
  for (const part of [$('side-sizes'), $('side-checks'), $('side-tests'), document.querySelector('aside footer'), $('code')]) part.inert = on;
}
// waits for the start page to become a viewer, of another model than `from`; gives the error if the model doesn't compile
async function opened(from) {
  let answered = Date.now();
  while (true) {
    await new Promise(r => setTimeout(r, 300));
    const viewer = await fetch('/folders').catch(() => undefined);  // the start page has none
    const { current } = viewer?.ok ? await viewer.json().catch(() => ({})) : {};
    if (current && current !== from) break;
    const start = viewer && !viewer.ok ? await fetch('/launch').catch(() => undefined) : undefined;
    const { error } = start?.ok ? await start.json().catch(() => ({})) : {};
    if (error) return error;
    if (viewer) answered = Date.now();
    $('offline').hidden = Date.now() - answered < 15000;  // nobody has the port for a moment when it changes hands
  }
  $('offline').hidden = true;
}
// everything about the model that was open, as on a fresh page; the layout, the tree and the page's own settings stay
function forget() {
  $('menu').hidden = $('file-menu').hidden = $('add-menu').hidden = true;
  renamer.close();
  newNames = [];
  added = undefined;
  bevel.stop();
  hole.stop();
  pen.stop();
  push.stop();
  mover.stop();
  measure.stop();
  moves = [];
  newFiles.clear();
  picker.clear();
  picker.say('');
  compared.clear();
  hideSketch();
  [sketchable, sketchAgain] = [true, false];
  drawn.clear();
  drawnShown = drawnTurn;  // an answer on its way is the old model's
  pieces.forEach(removePiece);
  pieces = [];
  fitShapes.forEach(g => g.dispose());
  fitShapes = new Map();
  fit = fitList = picked = pickedNeed = undefined;
  needs = [];
  view = { reads: {}, colors: { parts: {}, layers: {}, sizes: {} }, places: {}, requirements: { summary: '', details: {} } };
  codeColors = [];
  tester.reset();
  choosing = isolated = selected = size = asked = asking = undefined;
  found.clear();
  pointing = allSizes = false;
  groups = [];
  drawnLayers = unfolded = undefined;
  $('layers').replaceChildren(fadeRow);
  $('opacity').value = 1;
  explode.reset();
  $('cut').value = 0.5;
  $('axis').querySelector('[data-axis=x]').click();
  for (const name of ['explode', 'cut']) openTool(name, false);
  flipped = false;
  homeView = new THREE.Vector3(1, -1.3, 0.8);
  inputs.clear();
  openAdvanced.clear();
  $('sizes').replaceChildren();
  drawConstants([]);
  maker.clear();
  sizeNames.clear();
  definitions = lastSeen = shownId = undefined;
  edited = waiting = holding = false;
  shown = {};
  code = new Map();
  gitLines = new Map();
  drafts.clear();
  others.clear();
  asker.reset();
  codeVersion = shownFile = shownLine = wrong = typingAt = undefined;
  editing = drawLater = typed = saveFailed = false;
  delete editor.dataset.file;
  notice = '';
  keepHistory([], []);  // undo belongs to the model's files
  cycle = undefined;
  buildSteps = [];
  closeTiming();
  message([]);
  drawIsolation();
  filterSizes();
  drawFit();
  drawRequirements();
  drawMarks();
  editor.remove();
  $('files').replaceChildren();
  $('source').replaceChildren();
}
drawFolders();

poll();
setInterval(poll, 300);
