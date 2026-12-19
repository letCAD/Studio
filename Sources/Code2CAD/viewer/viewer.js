import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { STLLoader } from 'three/addons/loaders/STLLoader.js';
import { changes } from './compare.js';

const $ = id => document.getElementById(id);

// layers from the model: label, color, printed, visible, file and find (where its code is), plus on and clear here
let groups = [];

// ---- scene

const renderer = new THREE.WebGLRenderer({ canvas: $('view'), antialias: true, alpha: true, stencil: true });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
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

const plane = new THREE.Plane(new THREE.Vector3(-1, 0, 0), 0);
let pieces = [];
let bounds = new THREE.Box3(new THREE.Vector3(-25, -50, -30), new THREE.Vector3(25, 40, 30));
let dirty = true;
const redraw = () => { dirty = true; };
controls.addEventListener('change', redraw);

new ResizeObserver(() => {
  const { clientWidth: w, clientHeight: h } = renderer.domElement.parentElement;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
  redraw();
}).observe(renderer.domElement.parentElement);

renderer.setAnimationLoop(() => {
  if (!dirty) return;
  dirty = false;
  renderer.render(scene, camera);
});

function look(direction) {
  const center = bounds.getCenter(new THREE.Vector3());
  const size = bounds.getSize(new THREE.Vector3()).length();
  controls.target.copy(center);
  camera.position.copy(center).addScaledVector(direction.normalize(), size * 2);
  controls.update();
  redraw();
}

// the stencil counts walls in front of the cut, so solid plastic gets a flat face there
function stencil(geometry, side, op) {
  const material = new THREE.MeshBasicMaterial({
    side, colorWrite: false, depthWrite: false, depthTest: false, clippingPlanes: [plane], stencilWrite: true,
    stencilFunc: THREE.AlwaysStencilFunc, stencilFail: op, stencilZFail: op, stencilZPass: op,
  });
  return new THREE.Mesh(geometry, material);
}

// part: name, layer, color and explode offset from the report
function makePiece(part, geometry, order) {
  const name = part.name;
  const group = groups.find(g => g.label === part.layer) ?? { label: part.layer, color: 0x999999, on: true, clear: 0 };
  const tint = part.color ?? group.color;
  const root = new THREE.Group();
  const solid = new THREE.Mesh(geometry, new THREE.MeshStandardMaterial({ color: tint, roughness: 0.65, side: THREE.DoubleSide }));
  const edges = new THREE.LineSegments(new THREE.EdgesGeometry(geometry, 32), new THREE.LineBasicMaterial({ color: 0x10151d, transparent: true, opacity: 0.35 }));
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
  return { marks: [], name, group, tint, move: part.explode, root, solid, edges, counters, face, box: new THREE.Box3().setFromBufferAttribute(geometry.getAttribute('position')) };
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
const seen = p => isolated ? (isolated.part ? p.name === isolated.part : p.group.label === isolated.layer) : p.group.on;
function isolate(next) {
  isolated = next && JSON.stringify(next) !== JSON.stringify(isolated) ? next : undefined;
  drawIsolation();
  arrange();
  look(camera.position.clone().sub(controls.target));
}
function drawIsolation() {
  const name = isolated?.part?.replaceAll('_', ' ') ?? isolated?.layer;
  $('isolated').hidden = !isolated;
  $('isolated').firstChild.textContent = isolated ? `Only ${name}` : '';
  for (const g of groups) {
    g.row?.classList.toggle('aside', !!isolated && !(isolated.layer === g.label || pieces.some(p => p.name === isolated.part && p.group === g)));
    g.alone?.setAttribute('aria-pressed', isolated?.layer === g.label);
  }
}
$('isolated').lastChild.onclick = () => isolate();

let flipped = false;
function arrange() {
  if (isolated && pieces.length && !pieces.some(seen)) { isolated = undefined; drawIsolation(); }
  const axis = $('axis').value;
  const spread = Number($('explode').value);
  const all = new THREE.Box3();
  for (const p of pieces) {
    p.root.position.fromArray(p.move).multiplyScalar(spread);
    if (seen(p)) all.union(p.box.clone().translate(p.root.position));
  }
  if (!all.isEmpty()) bounds = all;
  $('cut').disabled = $('flip').disabled = !axis;
  if (axis) {
    const at = THREE.MathUtils.lerp(bounds.min[axis], bounds.max[axis], Number($('cut').value));
    const sign = flipped ? 1 : -1;
    plane.normal.set(0, 0, 0);
    plane.normal[axis] = sign;
    plane.constant = -sign * at;
  }
  for (const p of pieces) {
    p.root.visible = seen(p);
    p.face.visible = seen(p) && !!axis;
    p.counters.forEach(c => { c.visible = !!axis; });
    for (const m of [p.solid.material, p.edges.material]) m.clippingPlanes = axis ? [plane] : null;
    if (axis) {
      plane.coplanarPoint(p.face.position);
      p.face.lookAt(p.face.position.clone().add(plane.normal));
    }
  }
  for (const m of marks) m.clippingPlanes = axis ? [plane] : null;
  drawSelection();
}

// the selected part keeps its colour and gets strong edges, the others turn grey
let selected; // name of a part, so it survives a rebuild
const grey = new THREE.Color(0xb4bac4);
function drawSelection() {
  const piece = pieces.find(p => p.name === selected && seen(p));
  for (const p of pieces) {
    const color = new THREE.Color(p.tint);
    if (piece ? p !== piece : pointing) color.lerp(grey, 0.8);
    p.solid.material.color.copy(color);
    p.solid.material.emissive.copy(color).multiplyScalar(p === piece ? 0.25 : 0);
    p.face.material.color.copy(color).multiplyScalar(0.75);
    p.edges.material.opacity = p === piece ? 1 : piece || pointing ? 0.2 : 0.35;
    fade(p);
  }
  for (const g of groups) {
    g.row?.classList.toggle('selected', g === piece?.group);
    if (g.row) g.row.hidden = pieces.length > 0 && !pieces.some(p => p.group === g);
  }
  redraw();
}

function fade(p) {
  const clear = p.group.clear;
  for (const m of [p.solid.material, p.face.material, ...p.counters.map(c => c.material)]) {
    if (m.transparent !== clear > 0) { m.transparent = clear > 0; m.needsUpdate = true; }
  }
  for (const m of [p.solid.material, p.face.material]) { m.opacity = 1 - clear; m.depthWrite = !clear; }
  p.edges.material.opacity *= 1 - 0.6 * clear; // an outline stays at full transparency
}

function select(name) {
  selected = name;
  pointAt();
  drawSelection();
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
  if (key) selected = undefined;
  findChanges();
}

// called again after every poll, so it follows the model
async function findChanges() {
  const { report, building, code: version } = shown;
  const id = size && report && JSON.stringify([size, version, report.values.map(v => v.value)]);
  if (id === asked && (!id || found.has(id) || asking)) return;
  asked = id;
  drawMarks();
  if (!id || found.has(id) || building === 'code' || building === 'draft') return;
  const mine = asking = {};
  drawHint();
  const result = await compareModels(size).catch(() => undefined);
  if (result) found.set(id, result);
  if (found.size > 80) found.delete(found.keys().next().value);
  if (asking !== mine) return;
  asking = undefined;
  if (asked === id) drawMarks(); // without a result the next poll tries again
}
let asking;

async function compareModels(key) {
  await new Promise(r => setTimeout(r, 150)); // not for sizes that are only passed
  if (size !== key) return;
  const reply = await post('/nudge', [key]);
  if (reply.status === 404) return { error: 'Restart the viewer to see what it changes' };
  if (reply.status === 422) return { error: "Couldn't find what it changes" };
  if (!reply.ok) return;
  const { before, after } = await reply.json();
  const [a, b] = await Promise.all([before, after].map(async base => {
    const report = await (await fetch(`${base}report.json`)).json();
    const files = [...report.parts, ...report.references];
    const shapes = await Promise.all(files.map(f => loader.loadAsync(base + f.file)));
    return { report, positions: new Map(files.map((f, i) => [f.name, shapes[i].getAttribute('position').array])) };
  }));
  const parts = [...a.positions].map(([name, positions]) => ({ name, before: positions, after: b.positions.get(name) }));
  return { parts: changes(parts, a.report.anchors, b.report.anchors) };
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
  drawHint();
}

function drawHint() {
  const result = found.get(asked);
  const label = shown.report?.values.find(v => v.key === size)?.label;
  $('hint').hidden = !label;
  if (!label) return;
  const labels = [...new Set((result?.parts ?? []).map(c => pieces.find(p => p.name === c.name)?.group.label).filter(Boolean))];
  $('hint').replaceChildren(Object.assign(document.createElement('strong'), { textContent: label }),
    !result ? 'Finding what it changes…' : result.error ?? (!labels.length ? "Doesn't change the shape right now"
      : `${result.parts[0].moves ? 'Moves' : 'Changes'}: ${labels.join(', ')}`));
}

function pieceAt(e) {
  const r = renderer.domElement.getBoundingClientRect();
  const ray = new THREE.Raycaster();
  ray.setFromCamera(new THREE.Vector2((e.clientX - r.left) / r.width * 2 - 1, 1 - (e.clientY - r.top) / r.height * 2), camera);
  const hits = ray.intersectObjects(pieces.filter(seen).map(p => p.solid), false)
    .filter(h => !$('axis').value || plane.distanceToPoint(h.point) >= 0)
    .map(h => pieces.find(p => p.solid === h.object));
  return hits.find(p => p.group.clear < 0.3) ?? hits[0]; // what shows through comes first
}

// without dragging, a click shows the code of that part and a right-click its menu
let pressed;
renderer.domElement.addEventListener('pointerdown', e => { pressed = [e.clientX, e.clientY]; });
renderer.domElement.addEventListener('pointerup', e => {
  if (!pressed || Math.hypot(e.clientX - pressed[0], e.clientY - pressed[1]) > 4) return;
  const piece = pieceAt(e);
  select(piece?.name);
  if (!piece) return;
  if (e.button === 2 || (e.button === 0 && e.ctrlKey)) openMenu(piece.name, e);
  else if (e.button === 0 && piece.group.file) showCode(piece.group.file, piece.group.find);
});

// ---- export

let exportName; // part the menu is open for
let shown = {}; // state of the model on screen

function openMenu(name, e) {
  exportName = name;
  const menu = $('menu');
  menu.firstChild.textContent = name.replaceAll('_', ' ').replace(/^./, c => c.toUpperCase());
  drawMenu();
  $('isolate').textContent = isolated?.part === name ? 'Show all' : 'Isolate';
  menu.hidden = false;
  menu.style.left = `${Math.min(e.clientX, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${Math.min(e.clientY, innerHeight - menu.offsetHeight - 8)}px`;
  $('export-stl').focus();
}

// a draft has no threads, so only the exact model can be exported
function drawMenu() {
  const { report, building } = shown;
  const ready = report && !report.draft && building !== 'code' && building !== 'draft';
  $('export-stl').disabled = $('export-step').disabled = !ready;
  $('menu').lastChild.textContent = !ready ? (building ? 'Ready when the exact model is built' : 'Press Rebuild first, this is only a draft')
    : report.problems.length ? 'Some checks failed, see the list on the left' : '';
}

function download(kind) {
  const { report, base } = shown;
  const part = [...report.parts, ...report.references].find(p => p.name === exportName);
  const file = kind === 'stl' ? part.file : part.file.replace(/\.stl$/, '.step');
  Object.assign(document.createElement('a'), { href: base + file, download: `${part.name}.${kind}` }).click();
  $('menu').hidden = true;
}
$('isolate').onclick = () => { $('menu').hidden = true; isolate({ part: exportName }); };
$('export-stl').onclick = () => download('stl');
$('export-step').onclick = () => download('step');
addEventListener('pointerdown', e => { if (!$('menu').contains(e.target)) $('menu').hidden = true; }, true);
addEventListener('keydown', e => {
  if (e.key !== 'Escape') return;
  if (!$('menu').hidden) $('menu').hidden = true;
  else if (e.target.matches('#source input')) return;
  else if (selected) select();
  else if (isolated) isolate();
});

const loader = new STLLoader();
let shownId;
async function show(state) {
  const { base, report } = state;
  shownId = report.id;
  const files = [...report.parts, ...report.references];
  let loaded;
  try {
    loaded = await Promise.all(files.map(f => loader.loadAsync(base + f.file)));
  } catch {
    shownId = undefined; // replaced while loading, the next poll retries
    return;
  }
  if (shownId !== report.id) return loaded.forEach(g => g.dispose());
  const first = pieces.length === 0;
  makeLayers(report);
  pieces.forEach(removePiece);
  pieces = files.map((f, i) => makePiece(f, loaded[i], i + 1));
  arrange();
  drawMarks();
  if (first) look(new THREE.Vector3(...(report.views[0]?.direction ?? [1, -1.3, 0.8])));
}

// ---- sizes

const inputs = new Map();
const places = new Map(); // the struct and property of each size in the code
let edited = false; // changed here, and not built yet

let definitions; // everything about the sizes except their values

// called again when the code adds a size or changes a default
function makeSizes(values) {
  const sections = new Map();
  const open = [...document.querySelectorAll('#sizes details[open] summary')].map(s => s.textContent);
  inputs.clear();
  $('sizes').replaceChildren();
  places.clear();
  for (const v of values) {
    places.set(v.key, { owner: v.owner, field: v.field });
    if (!sections.has(v.group)) {
      const section = document.createElement('details');
      section.open = open.length ? open.includes(v.group) : sections.size < 2;
      section.append(Object.assign(document.createElement('summary'), { textContent: v.group }));
      sections.set(v.group, section);
      $('sizes').append(section);
    }
    const row = Object.assign(document.createElement('div'), { className: 'size' });
    const label = Object.assign(document.createElement('label'), { textContent: v.label, htmlFor: v.key });
    const limits = { min: v.min, max: v.max, value: v.value };
    const number = Object.assign(document.createElement('input'), { type: 'number', id: v.key, step: 'any', ...limits });
    const slider = Object.assign(document.createElement('input'), { type: 'range', step: v.max - v.min > 20 ? 0.1 : 0.05, ...limits });
    slider.setAttribute('aria-label', v.label);
    slider.value = v.value;
    slider.addEventListener('input', () => { edited = true; number.value = slider.value; mark(); });
    slider.addEventListener('change', changed);
    number.addEventListener('change', () => {
      const n = Number.parseFloat(number.value);
      number.value = Number.isFinite(n) ? Math.min(v.max, Math.max(v.min, n)) : v.standard;
      slider.value = number.value;
      changed();
    });
    const restore = Object.assign(document.createElement('button'), { className: 'restore', textContent: '×', title: `Back to ${v.standard}`, ariaLabel: `${v.label}, back to ${v.standard}` });
    restore.onclick = () => {
      number.value = slider.value = v.standard;
      (box ?? slider).focus(); // the button is hidden now
      changed();
    };
    const tick = Object.assign(document.createElement('span'), { className: 'tick' });
    tick.style.setProperty('--at', Math.min(1, Math.max(0, (v.standard - v.min) / (v.max - v.min))));
    row.append(label, restore, number, slider, tick);
    let box;
    if (v.toggle) {
      box = Object.assign(document.createElement('input'), { type: 'checkbox', id: v.key });
      box.onchange = () => { number.value = slider.value = Number(box.checked); changed(); };
      row.classList.add('switch');
      row.replaceChildren(box, label, restore);
    }
    for (const event of ['focusin', 'pointerdown']) row.addEventListener(event, () => { showSizeCode(v.key); pointAt(box ? undefined : v.key); });
    sections.get(v.group).append(row);
    inputs.set(v.key, { row, number, slider, box, standard: v.standard });
  }
  mark();
}

// only the sizes that differ from the Swift defaults
function current() {
  return Object.fromEntries([...inputs].filter(([, i]) => Number(i.number.value) !== i.standard).map(([k, i]) => [k, Number(i.number.value)]));
}

function mark() {
  const now = current();
  for (const [key, i] of inputs) {
    i.row.classList.toggle('changed', key in now);
    if (i.box) i.box.checked = Number(i.number.value) > 0.5;
  }
  for (const section of $('sizes').children) section.firstChild.dataset.changed = section.querySelectorAll('.changed').length || '';
  $('save').disabled = unsaved().length === 0;
  $('reset').disabled = Object.keys(now).length === 0;
  if (JSON.stringify(now) !== drawnTrials) drawCode();
}

function setSizes(values) {
  for (const [key, i] of inputs) i.number.value = i.slider.value = values[key] ?? i.standard;
  mark();
}

const post = (path, values) => fetch(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(values) });

let waiting = false; // a rebuild that could not reach the builder
async function rebuild() {
  loading('Building draft…');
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
  if (text) $('loader').lastChild.textContent = text;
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
  edited = true;
  mark();
  if ($('live').checked) rebuild();
}

$('build').onclick = rebuild;
$('reset').onclick = () => { setSizes({}); changed(); };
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
async function poll() {
  if (busy || switching) return;
  busy = true;
  try {
    const state = await (await fetch('/state')).json();
    const { report, building, error } = state;
    offline(false);
    if (waiting) {
      waiting = false;
      setTimeout(rebuild);
    }
    if (state.code !== codeVersion) await loadCode(state.code);
    markError(error);
    if (report) {
      const now = JSON.stringify(report.values.map(v => [v.key, v.group, v.label, v.min, v.max, v.standard])); // the JSON order varies
      if (now !== definitions) {
        const kept = edited && current();
        definitions = now;
        makeSizes(report.values.map(v => ({ ...v, value: kept ? kept[v.key] ?? v.standard : v.value })));
      }
      const matches = report.values.every(v => Number(inputs.get(v.key).number.value) === v.value);
      if (matches) edited = false;
      // built from another window, or by `make build`
      else if (!edited && report.id !== lastSeen) setSizes(Object.fromEntries(report.values.map(v => [v.key, v.value])));
      lastSeen = report.id;
      if (report.id !== shownId) await show(state);
    }
    mark();
    loading(building === 'code' ? 'Compiling your code…' : building === 'draft' ? 'Building draft…' : !report && building ? 'Loading model…' : '');
    shown = state;
    drawMenu();
    findChanges();
    const stale = report && report.values.some(v => Number(inputs.get(v.key).number.value) !== v.value);
    const status = $('status');
    status.className = building ? 'busy' : error ? 'bad' : '';
    status.textContent = building === 'code' ? 'Compiling your code…'
      : building === 'draft' ? 'Building draft…'
      : building ? 'Draft shown, building exact model…'
      : error ? 'Build failed, showing the last good model'
      : !report ? 'No model yet'
      : stale ? 'These sizes are not built yet, press Rebuild'
      : report.draft ? 'Draft, not checked'
      : report.problems.length ? 'Built, but checks failed' : `All checks passed (${report.seconds.toFixed(0)} s)`;
    message([...(notice ? [['bad', notice]] : []), ...(error ? [['bad', error]] : []), ...(report?.problems ?? []).map(p => ['bad', p]), ...(report?.notes ?? []).map(n => ['note', n])]);
  } catch {
    offline(true);
  }
  busy = false;
}

// ---- code

let codeVersion;
let code = new Map();
let shownFile;
let shownLine; // text to look for, so it survives edits above it
let wrong; // [file, line number] of a compile error

async function loadCode(version) {
  const files = await (await fetch('/code')).json();
  codeVersion = version;
  code = new Map(files.filter(f => f.name !== 'main.swift').map(f => [f.name, f.text]));
  drawCode();
}

const escape = t => t.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const token = /(\/\/.*$)|("(?:\\.|[^"\\])*")|\b(import|struct|class|enum|extension|protocol|func|init|let|var|return|if|else|guard|for|in|where|while|switch|case|default|try|throw|throws|do|catch|self|Self|nil|true|false|private|static|typealias|inout|continue|break|some|any)\b|(?<![$.\w])(\d+(?:\.\d+)?)(?![\w]|\.\d)|((?<=\b(?:struct|class|enum|extension|protocol|typealias)\s+)[A-Za-z_]\w*)|((?<=\b(?:var|let|func|case)\s+)[A-Za-z_]\w*)|((?<!\bimport\s+)\b[A-Z]\w*)/g; // not $0.1 or pair.0; then declared types, declared names, type names
function paint(line) {
  let html = '', at = 0;
  for (const m of line.matchAll(token)) {
    const tag = m[1] ? 'i' : m[2] ? 'q' : m[3] ? 'b' : m[4] ? 'var' : m[5] ? 'em' : m[6] ? 's' : 'u';
    html += `${escape(line.slice(at, m.index))}<${tag}${m[4] ? ` data-column="${m.index}"` : ''}>${escape(m[0])}</${tag}>`;
    at = m.index + m[0].length;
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
  if (others.has(shownFile)) tabs.push([shownFile, `${others.get(shownFile).label} (read-only)`]);
  $('files').replaceChildren(...tabs.map(([name, label]) => {
    const button = Object.assign(document.createElement('button'), { textContent: label, onclick: () => showCode(name) });
    button.setAttribute('aria-pressed', name === shownFile);
    return button;
  }));
  markTreeFile();
  const lines = (code.get(shownFile) ?? others.get(shownFile)?.text ?? '').trimEnd().split('\n');
  const on = shownLine ? lines.findIndex(l => l.includes(shownLine)) : -1;
  $('source').replaceChildren(...lines.map((text, i) => {
    const row = document.createElement('div');
    row.innerHTML = paint(text);
    row.classList.toggle('on', i === on);
    if (i === on) row.querySelectorAll('var').forEach(v => { v.tabIndex = 0; });
    row.classList.toggle('wrong', wrong?.[0] === shownFile && wrong[1] === i + 1);
    return row;
  }));
  showTrials();
  if (!scroll) return;
  const target = $('source').querySelector(scroll);
  $('source').scrollTo({ left: 0, top: target ? target.offsetTop - $('source').offsetTop - $('source').clientHeight / 3 : 0 });
}

function showCode(file, line) {
  if (file === shownFile && line === shownLine) return;
  [shownFile, shownLine] = [file, line];
  drawCode('.on');
}

// a size is a `var field: Double = value` line after `struct Owner`
function placeOf(key) {
  const where = places.get(key);
  if (!where) return;
  const owner = new RegExp(`\\bstruct ${where.owner}\\b`);
  const pattern = new RegExp(`^(\\s*(?:public )?var ${where.field}: Double = )([\\d.]*)`);
  for (const [file, text] of code) {
    const lines = text.split('\n');
    const from = lines.findIndex(l => owner.test(l));
    if (from < 0) continue;
    const line = lines.findIndex((l, i) => i > from && pattern.test(l));
    if (line < 0) return;
    const [, start, old] = lines[line].match(pattern);
    return { file, line, column: start.length, text: start.trim(), old };
  }
}

// slider values that the Swift files don't have yet
function unsaved() {
  return Object.entries(current()).flatMap(([key, value]) => {
    const place = placeOf(key);
    return place && Number(place.old) !== value ? [{ ...place, new: String(Number(value.toFixed(6))) }] : [];
  });
}

function showSizeCode(key) {
  const place = placeOf(key);
  if (place) showCode(place.file, place.text);
}

// puts the slider values in the shown code, the file still has its own number
let drawnTrials;
function showTrials() {
  drawnTrials = JSON.stringify(current());
  for (const place of unsaved()) {
    if (place.file !== shownFile) continue;
    const row = $('source').children[place.line];
    const number = row.querySelector(`var[data-column="${place.column}"]`);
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
      if (place?.file === edit.file && place.line === edit.line) i.number.value = i.slider.value = edit.new;
    }
  }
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
  const saved = await saveNumbers(back ? edits.map(e => ({ ...e, old: e.new, new: e.old })) : edits);
  if (!saved && !notice.includes('changed')) return; // can be tried again
  if (!saved) return back ? keepHistory(undo.slice(0, -1), redo) : keepHistory(undo, redo.slice(0, -1));
  if (back) keepHistory(undo.slice(0, -1), [...redo, edits]);
  else keepHistory([...undo, edits], redo.slice(0, -1));
  const at = edits.find(e => e.file === shownFile) ?? edits[0];
  [shownFile, shownLine] = [at.file, code.get(at.file).split('\n')[at.line]];
  drawCode('.on');
}

let steps = Promise.resolve(); // one at a time, even when the keys are pressed quickly
addEventListener('keydown', e => {
  if (!(e.metaKey || e.ctrlKey) || e.altKey || e.key.toLowerCase() !== 'z') return;
  if (e.target.matches('input:not([type=range], [type=checkbox])')) return; // undoes the typing instead
  e.preventDefault();
  steps = steps.then(() => stepHistory(!e.shiftKey));
});

function editNumber(number) {
  const shown = number.textContent;
  const old = number.dataset.file ?? shown; // in the file
  const place = { file: shownFile, line: [...$('source').children].indexOf(number.closest('div')), column: Number(number.dataset.column), old };
  const typed = number.closest('div').textContent.includes(': Double = ');
  const input = Object.assign(document.createElement('input'), { value: shown, inputMode: 'decimal', ariaLabel: `New value for ${shown}` });
  const fit = () => { input.style.width = `${input.value.length + 2}ch`; };
  const key = [...inputs.keys()].find(k => { const p = placeOf(k); return p?.file === place.file && p.line === place.line; });
  if (key) pointAt(key);
  let open = true;
  editing = true;
  notice = '';
  const close = async keep => {
    if (!open) return;
    open = false;
    let text = input.value.trim().replace(',', '.');
    if (old.includes('.') && /^\d+$/.test(text) && !typed) text += '.0'; // else Swift may divide whole numbers
    const change = keep && text !== old;
    const valid = /^\d{1,6}(\.\d{1,6})?$/.test(text);
    number.textContent = change && valid ? text : shown;
    input.replaceWith(number);
    editing = false;
    if (change && !valid) notice = `"${input.value}" is not a positive number, the code still says ${old}`;
    if (change && valid) {
      const edit = { ...place, new: text };
      if (await saveNumbers([edit])) keepHistory([...history.undo, [edit]], []);
      else number.textContent = shown;
      drawLater = true;
    }
    if (drawLater) { drawLater = false; drawCode(); }
  };
  input.oninput = fit;
  input.onblur = () => close(input.value !== shown); // Enter also saves an unchanged slider value
  input.onkeydown = e => {
    if (e.key === 'Enter') close(true);
    if (e.key === 'Escape') close(false);
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return;
    e.preventDefault();
    const digits = input.value.split(/[.,]/)[1]?.length ?? 0; // one step of the last digit
    const next = Number(input.value.replace(',', '.')) + (e.key === 'ArrowUp' ? 1 : -1) * 10 ** -digits;
    if (next >= 0) input.value = next.toFixed(digits);
    fit();
  };
  number.replaceWith(input);
  fit();
  input.select();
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
  $('toggle-code').textContent = on ? 'Hide code' : 'Show code';
  $('toggle-code').setAttribute('aria-expanded', on);
  localStorage.setItem('code', on ? 'on' : 'off');
}
$('toggle-code').onclick = () => toggleCode(document.body.classList.contains('no-code'));
toggleCode(localStorage.getItem('code') !== 'off');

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
    : ['width', Math.min(Math.max(innerWidth - move.clientX, 280), innerWidth - 340 - 320)];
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
const target = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3"/></svg>';
let drawnLayers;
// the layer list, title and camera buttons, kept when only sizes change
function makeLayers(report) {
  const now = JSON.stringify([report.title, report.layers, report.views]);
  if (now === drawnLayers) return;
  drawnLayers = now;
  document.title = $('title').textContent = report.title;
  const old = new Map(groups.map(g => [g.label, g]));
  groups = report.layers.map(l => ({ ...l, on: old.get(l.label)?.on ?? l.visible, clear: old.get(l.label)?.clear ?? 0 }));
  shownFile ??= groups.find(g => g.file)?.file;
  $('layers').replaceChildren();
  for (const printed of [true, false]) {
    const list = groups.filter(g => g.printed === printed);
    if (list.length) $('layers').append(Object.assign(document.createElement('h2'), { textContent: printed ? 'Printed' : 'Not printed' }));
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
      g.slider = Object.assign(document.createElement('input'), { type: 'range', min: 0, max: 1, step: 0.01, value: g.clear, title: 'Transparency', ariaLabel: `${g.label}, transparency` });
      g.slider.oninput = () => { g.clear = Number(g.slider.value); drawSelection(); };
      g.alone = Object.assign(document.createElement('button'), { className: 'alone', innerHTML: target, title: `Only ${g.label}`, ariaLabel: `Show only ${g.label}` });
      g.alone.onclick = () => isolate({ layer: g.label });
      row.append(show, swatch, Object.assign(document.createElement('span'), { textContent: g.label }), g.alone, g.slider);
      g.row = row;
      $('layers').append(row);
    }
  }
  $('layers').append(fadeRow);
  drawIsolation();
  $('views').replaceChildren(...report.views.map(v => Object.assign(document.createElement('button'), {
    textContent: v.label, onclick: () => look(new THREE.Vector3(...v.direction)),
  })));
}

$('clear').oninput = () => {
  for (const g of groups.filter(g => g.printed)) g.clear = g.slider.value = Number($('clear').value);
  drawSelection();
};
$('explode').oninput = $('cut').oninput = $('axis').onchange = arrange;
$('flip').onclick = () => { flipped = !flipped; arrange(); };

// the folders of the package, to switch model: the start page takes the port and compiles the other one
let switching = false;
let modelFolder = '';
const others = new Map(); // files outside the model, by path: read-only
async function drawFolders() {
  const { current, top } = await (await fetch('/folders')).json();
  if (!top) return;
  modelFolder = current;
  const here = current === top.path ? [] : current.slice(top.path.length + 1).split('/');
  $('folders').querySelector('summary').textContent = [top.name, ...here].join(' / ');
  $('folders').querySelector('.tree')?.remove();
  $('folders').append(folderTree({ ...top, children: [top] , files: [] }, { current, folder: switchTo, file: openFile }));
  $('folders').hidden = false;
  $('folders').open = localStorage.getItem('code2cad.folders') !== 'closed';
  $('folders').ontoggle = () => localStorage.setItem('code2cad.folders', $('folders').open ? 'open' : 'closed');
  const wanted = decodeURIComponent(location.hash.slice(1));  // a file asked for before switching model
  if (wanted) { window.history.replaceState(null, '', location.pathname); openFile(wanted); }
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
  const top = $('folders').querySelector('summary').textContent.split(' / ')[0];
  others.clear();
  others.set(path, { text: await reply.text(), label: path.includes(`/${top}/`) ? path.slice(path.indexOf(`/${top}/`) + top.length + 2) : name });
  showCode(path);
}
function markTreeFile() {
  for (const b of $('folders').querySelectorAll('.file')) {
    const on = b.dataset.path === shownFile || b.dataset.path === `${modelFolder}/${shownFile}`;
    on ? b.setAttribute('aria-current', 'true') : b.removeAttribute('aria-current');
  }
}
async function switchTo(folder, file) {
  if (folder.path === modelFolder) return;
  if (unsaved().length && !confirm('Sizes not saved to code will be lost. Open another model?')) return;
  switching = true;
  loading(`Opening ${folder.name}…`);
  $('status').className = 'busy';
  $('status').textContent = `Opening ${folder.name}…`;
  if (!(await fetch('/open', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ path: folder.path }) })).ok) {
    switching = false;
    $('status').className = 'bad';
    $('status').textContent = `Can't open ${folder.name}`;
    return;
  }
  while (!(await fetch('/launch').catch(() => undefined))?.ok) await new Promise(r => setTimeout(r, 200));
  sessionStorage.removeItem('edits');  // undo belongs to the model's files
  if (file) location.hash = encodeURIComponent(file);
  location.reload();
}
drawFolders();

poll();
setInterval(poll, 300);
