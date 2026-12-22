// Tests of the parts: how far one bends when it is pressed or bitten. A test is set up here by clicking the model and
// kept in the project's simulation.json; the server has Gmsh and CalculiX solve it, and the bent part is drawn here.
import * as THREE from 'three';

const element = (tag, props = {}, ...children) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children.filter(c => c !== undefined && c !== null && c !== false));
  return e;
};
const words = name => name.replaceAll('_', ' ');
const digits = (n, d = 2) => String(+n.toFixed(d));
// a very small one is written as such, as 0 would say that nothing happened
const mm = n => n && Math.abs(n) < 0.001 ? 'under 0.001 mm' : `${Math.abs(n) < 0.1 ? digits(n, 3) : digits(n)} mm`;
const mpa = n => digits(n, n < 1 ? 2 : n < 10 ? 1 : 0);
// what a value says, whatever order the server wrote its keys in
const says = v => JSON.stringify(v, (k, x) => x && typeof x === 'object' && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort(([a], [b]) => a < b ? -1 : 1)) : x);
const same = (a, b) => says(a) === says(b);
const directions = [['', 'Straight in'], ['1,0,0', 'Towards +X'], ['-1,0,0', 'Towards −X'], ['0,1,0', 'Towards +Y'], ['0,-1,0', 'Towards −Y'], ['0,0,1', 'Up, +Z'], ['0,0,-1', 'Down, −Z']];
// dark for nothing, yellow for the most; even steps to the eye, also without telling red from green
const ramp = ['#440154', '#414487', '#2a788e', '#22a884', '#7ad151', '#fde725'].map(c => new THREE.Color(c));
const rampAt = (t, into) => {
  const x = Math.min(Math.max(t, 0), 1) * (ramp.length - 1), i = Math.min(Math.floor(x), ramp.length - 2);
  return into.copy(ramp[i]).lerp(ramp[i + 1], x - i);
};

// ctx: { renderer, scene, plane, redraw, post, pieces(), bounds(), arrange(), deselect() }
export function testing(ctx) {
  const panel = document.querySelector('#tests'), body = panel.querySelector('div'), card = document.querySelector('#result');
  const note = element('div', { id: 'test-note', role: 'status', hidden: true });
  ctx.renderer.domElement.parentElement.append(note);
  const root = new THREE.Group();  // drawn over the model: what holds and presses, and the bent part
  const marks = new THREE.Group(), bent = new THREE.Group();
  root.add(marks, bent);
  ctx.scene.add(root);

  let page;  // what the server says: { file, error, tools, folder, install, installing, installFailure, presets }
  let saved;  // simulation.json as the server has it
  let open;  // the id of the test being looked at
  let pick;  // waiting for a click: { say, take(piece, hit) }
  let report;  // of the model shown
  let version;  // changes with the code and the sizes, unlike the report, which is another when only the checks are done
  let exact = false, running, queue = [];
  let problem = '';  // of saving or running
  let wanted;  // the tests asked for while Gmsh or CalculiX is missing, run once they are installed
  let installing;  // the step it is at
  const results = new Map();  // id: { result, version, settings, before }
  let drawing;  // { id, by: 'moves' or 'stress', scale }

  const file = () => page.file;
  const test = () => page && file().tests.find(t => t.id === open);
  const pieceOf = name => ctx.pieces().find(p => p.name === name);

  // ---- simulation.json

  async function load() {
    const reply = await fetch('/simulation').catch(() => undefined);
    if (!reply?.ok) return;  // an older viewer
    page = await reply.json();
    installing = page.installing;
    saved = structuredClone(page.file);
    panel.hidden = false;
    draw();
  }

  let saving = Promise.resolve();
  function save() {
    draw();
    saving = saving.then(async () => {
      if (!page || same(saved, file())) return;
      const next = structuredClone(file());
      const reply = await ctx.post('/simulation', { old: saved, new: next }).catch(() => undefined);
      if (reply?.ok) { saved = next; problem = ''; return; }
      problem = reply?.status === 409 ? 'simulation.json was changed elsewhere, so it was read again' : 'The change could not be saved';
      if (reply?.status === 409) await load(); else draw();
    });
    return saving;
  }

  // ---- picking places on the model

  function ask(say, part, take) {
    pick = { say, part, take };
    hideResult();
    note.textContent = `${say}, Esc to stop`;
    note.hidden = false;
    ctx.renderer.domElement.style.cursor = 'crosshair';
  }

  function cancel() {
    if (!pick) return false;
    pick = undefined;
    note.hidden = true;
    ctx.renderer.domElement.style.cursor = '';
    draw();
    return true;
  }

  function click(found) {
    if (!found) return;
    const { piece, hit } = found, want = pick;
    if (piece.name !== want.part) {
      note.textContent = `That is the ${words(piece.name)}. ${want.say} of the ${words(want.part)}: turn, cut or hide what is in front`;
      return;
    }
    const point = piece.solid.worldToLocal(hit.point.clone()), normal = hit.face.normal.clone();
    pick = undefined;
    note.hidden = true;
    ctx.renderer.domElement.style.cursor = '';
    want.take(place(piece, point, normal), piece, point, normal);
  }

  const round = v => v.toArray().map(n => +n.toFixed(4));
  const place = (piece, point, normal, radius) => ({ point: round(point), normal: round(normal), box: [round(piece.box.min), round(piece.box.max)], ...(radius && { radius }) });

  // where the other jaw is: straight through the part and out of its far side, along an axis when the surface nearly faces one
  function opposite(piece, point, normal, radius) {
    const way = normal.clone().negate();
    for (const axis of ['x', 'y', 'z']) if (Math.abs(way[axis]) > 0.97) way.set(0, 0, 0)[axis] = Math.sign(-normal[axis]);
    const ray = new THREE.Raycaster(piece.solid.localToWorld(point.clone()).addScaledVector(way, -0.01), way);
    const far = ray.intersectObject(piece.solid, false).filter(h => h.face.normal.dot(way) > 0.3).at(-1);
    return far && place(piece, piece.solid.worldToLocal(far.point.clone()), far.face.normal, radius);
  }

  // where a place is on the part as it is now, as the server works it out
  function now(p) {
    const box = pieceOf(test().part)?.box;
    if (!box) return new THREE.Vector3(...p.point);
    const [low, high] = p.box, a = box.min.toArray(), b = box.max.toArray();
    return new THREE.Vector3(...p.point.map((v, i) => high[i] - low[i] > 1e-6 ? a[i] + (v - low[i]) / (high[i] - low[i]) * (b[i] - a[i]) : v + a[i] - low[i]));
  }

  // ---- changing a test

  function add(part) {
    const pieces = ctx.pieces();
    part ??= (pieces.find(p => report?.parts.some(r => r.name === p.name)) ?? pieces[0])?.name;
    if (!page || !part) return;
    const blank = file().tests.find(t => !t.presses.length && !t.held.length);  // one begun and left is gone on with
    if (blank) { if (blank.part !== part) { blank.part = part; delete blank.clear; } } else {
      file().tests.push({ id: `test-${Date.now().toString(36)}`, name: `Test ${file().tests.length + 1}`, part, held: [], presses: [] });
    }
    file().materials[part] ??= page.presets[0];
    open = (blank ?? file().tests.at(-1)).id;
    panel.open = true;
    hideResult();
    save();
    body.querySelector('.editor')?.scrollIntoView({ block: 'start' });
  }

  // what a test needs before it can run
  const lacks = t => !t.presses.length ? 'Nothing presses on it yet' : !t.held.length && !t.presses.every(p => p.opposite) ? 'Needs a face that is held' : '';

  function hold() {
    const t = test();
    ask('Click a face that is held still', t.part, p => { t.held.push(p); save(); });
  }

  function press(kind) {
    const t = test(), radius = 3, force = t.presses[0]?.force ?? (kind === 'bite' ? 500 : 100);
    const say = { bite: 'Click where a tooth presses, the other side is found for you', spot: 'Click the spot to press', face: 'Click the face to press' }[kind];
    ask(say, t.part, (p, piece, point, normal) => {
      if (kind === 'face') t.presses.push({ at: p, force });
      else if (kind === 'spot') t.presses.push({ at: { ...p, radius }, force });
      else {
        const other = opposite(piece, point, normal, radius);
        if (other) t.presses.push({ at: { ...p, radius }, opposite: other, force });
        else problem = 'There is nothing on the other side of that point to bite on';
      }
      save();
    });
  }

  // a place that isn't found any more, clicked again
  function repick(name) {
    const t = test(), [kind, n] = name.split(' ');
    ask('Click the place again', t.part, p => {
      const old = kind === 'held' ? t.held[n] : kind === 'press' ? t.presses[n].at : t.presses[n].opposite;
      const next = { ...p, ...(old.radius && { radius: old.radius }) };
      if (kind === 'held') t.held[n] = next; else if (kind === 'press') t.presses[n].at = next; else t.presses[n].opposite = next;
      const last = results.get(t.id);
      if (last?.result.unclear) last.result.unclear = last.result.unclear.filter(u => u !== name);
      save();
    });
  }

  // ---- running

  // ---- Gmsh and CalculiX, asked for only when a test is run without them

  const ready = () => !!(page.tools.gmsh && page.tools.ccx);

  let slow;  // it has taken long enough to say what may hold it up

  async function install() {
    installing = 'Starting';
    slow = false;
    setTimeout(() => { if (installing) { slow = true; draw(); } }, 45000);
    draw();
    const reply = await ctx.post('/simulation/install', {}).catch(() => undefined);
    if (reply?.ok) return;  // /state says when it's done
    installing = undefined;
    page.installFailure = reply ? await reply.text() : "The builder isn't running";
    draw();
  }

  let looking = false;
  async function installed() {
    if (looking) return;
    looking = true;
    await saving;
    await load();
    looking = false;
    if (installing || !ready() || !wanted) return;
    if (exact) return run(wanted);  // otherwise as soon as the exact model is there
  }

  function installBox() {
    const missing = [!page.tools.gmsh && 'Gmsh', !page.tools.ccx && 'CalculiX'].filter(Boolean), both = missing.length > 1;
    const why = [!page.tools.gmsh && 'Gmsh cuts the part into small pieces', !page.tools.ccx && 'CalculiX works out how they bend'].filter(Boolean).join(', ');
    const from = [!page.tools.gmsh && "Gmsh from its makers' package on PyPI", !page.tools.ccx && 'CalculiX from conda-forge'].filter(Boolean).join(', ');
    const say = (text, props = {}) => element('p', { textContent: text, ...props });
    const buttons = (...all) => element('div', { className: 'buttons' }, ...all);
    if (installing) return element('div', { className: 'install' }, ...[say(`${installing}…`, { className: 'step' }), say(wanted ? 'The test runs by itself after this. It takes a minute or so.' : 'It takes a minute or so.'),
      slow && say("It's taking long. If you use a firewall, such as LuLu or Little Snitch, it may be asking whether micromamba, which fetches CalculiX, may connect. Look for its window."),
      buttons(button('Stop', () => { wanted = undefined; ctx.post('/simulation/install/stop', {}); }))].filter(Boolean));
    const later = button('Not now', () => { wanted = undefined; draw(); });
    if (page.installFailure) return element('div', { className: 'install' }, say(`${missing.join(' and ')} couldn't be installed:`), element('code', { textContent: page.installFailure }),
      say('Try again, or paste this in Terminal and press Run after it:'), element('code', { textContent: page.install }),
      buttons(button('Try again', install), button('Copy', () => navigator.clipboard.writeText(page.install)), later));
    return element('div', { className: 'install' }, say(`Running a test needs ${missing.join(' and ')}, ${both ? 'two free programs' : 'a free program'} apart from Studio. ${why}.`),
      say(`Install ${both ? 'them' : 'it'} now? ${from}, about ${both ? 160 : page.tools.gmsh ? 30 : 125} MB in ${page.folder}`),
      buttons(button('Install and run', install, { className: 'primary' }), later));
  }

  // asked of the settings alone: a new name doesn't make a result old, nor does the size of a face written after a run
  const settings = t => says(JSON.parse(JSON.stringify([t.part, t.presses, t.held, t.limit, t.clear, t.fine, file().materials[t.part]], (k, v) => k === 'area' ? undefined : v)));
  const old = (t, r) => r.version !== version || r.settings !== settings(t);

  async function run(ids) {
    problem = '';
    await saving;
    if (!ready()) await load();  // they may have been installed since
    if (!ready()) { wanted = ids; page.installFailure = undefined; return draw(); }
    wanted = undefined;
    queue = [...ids];
    await next();
  }

  async function next() {
    const id = queue.shift(), t = page && file().tests.find(t => t.id === id);
    if (!t) return draw();
    const asked = { id, version, settings: settings(t), step: 'Starting', seen: false };
    running = asked;
    draw();
    const reply = await ctx.post('/simulate', { id }).catch(() => undefined);
    if (!reply?.ok) {
      running = undefined;
      queue = [];
      problem = reply ? await reply.text() : "The builder isn't running";
      return draw();
    }
    running.file = (await reply.json()).result;
  }

  async function finished() {
    const done = running;
    running = undefined;
    const reply = await fetch(done.file).catch(() => undefined);
    const result = reply?.ok ? await reply.json() : { error: 'It stopped without an answer' };
    const t = file().tests.find(t => t.id === done.id);
    if (t && result.error !== 'Stopped') {
      const last = results.get(t.id);
      results.set(t.id, { result, version: done.version, settings: done.settings, before: !last || last.result.error ? undefined : last.result });
      if (!result.error) {
        // the size of each whole face, to notice when another one is found later
        t.held.forEach((p, i) => { if (!p.radius) p.area ??= +result.held[i].area.toFixed(3); });
        t.presses.forEach((p, i) => { if (!p.at.radius) p.at.area ??= +result.presses[i].area.toFixed(3); });
        open = t.id;
        if (!pick) showResult(t.id);
      }
    }
    save();
    if (queue.length) next();
  }

  // ---- drawing on the model

  function empty(group) {
    for (const o of [...group.children]) {
      group.remove(o);
      o.traverse(c => { c.geometry?.dispose(); c.material?.map?.dispose(); c.material?.dispose(); });
    }
  }

  function arrow(tip, way, color, length) {
    const material = new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true, opacity: 0.9 });
    const head = new THREE.Mesh(new THREE.ConeGeometry(length * 0.12, length * 0.32, 20).translate(0, -length * 0.16, 0), material);
    const shaft = new THREE.Mesh(new THREE.CylinderGeometry(length * 0.035, length * 0.035, length * 0.7, 12).translate(0, -length * 0.65, 0), material.clone());
    const group = new THREE.Group();
    group.add(head, shaft);
    group.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), way.clone().normalize());
    group.position.copy(tip);
    group.traverse(o => { o.renderOrder = 110; });
    return group;
  }

  // a disc of the spot's size on the surface
  function disc(at, normal, radius, color) {
    const mesh = new THREE.Mesh(new THREE.CircleGeometry(radius, 40), new THREE.MeshBasicMaterial({ color, side: THREE.DoubleSide, depthTest: false, transparent: true, opacity: 0.45 }));
    mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 0, 1), normal.clone().normalize());
    mesh.position.copy(at);
    mesh.renderOrder = 109;
    return mesh;
  }

  function drawMarks() {
    empty(marks);
    const t = panel.open && test();
    if (t && pieceOf(t.part)) {
      const length = ctx.bounds().getSize(new THREE.Vector3()).length() * 0.12;
      const dot = length * 0.12;
      for (const p of t.held) marks.add(disc(now(p), new THREE.Vector3(...p.normal), p.radius ?? dot * 1.6, 0x2563eb));
      for (const p of t.presses) {
        const at = now(p.at), normal = new THREE.Vector3(...p.at.normal), other = p.opposite && now(p.opposite);
        const way = other ? other.clone().sub(at) : p.direction ? new THREE.Vector3(...p.direction) : normal.clone().negate();
        marks.add(disc(at, normal, p.at.radius ?? dot * 1.6, 0xe11d1d), arrow(at, way, 0xe11d1d, length));
        if (other) marks.add(disc(other, new THREE.Vector3(...p.opposite.normal), p.opposite.radius, 0xe11d1d), arrow(other, way.clone().negate(), 0xe11d1d, length));
      }
    }
    marks.traverse(o => { if (o.material) o.material.clippingPlanes = null; });
    ctx.redraw();
  }

  const lengths = moves => Float32Array.from({ length: moves.length / 3 }, (_, i) => Math.hypot(moves[3 * i], moves[3 * i + 1], moves[3 * i + 2]));

  function showResult(id, by = drawing?.by ?? 'moves') {
    const r = results.get(id)?.result;
    if (!r || r.error) return hideResult();
    const size = ctx.bounds().getSize(new THREE.Vector3()).length();
    // As it really is, until the slider is moved: enlarged, it can seem to reach a part that it doesn't
    const seen = Math.max(1, Math.min(1000, size * 0.04 / Math.max(r.most.value, 1e-9)));  // enough to be seen well
    drawing = { id, by, scale: drawing?.id === id ? drawing.scale : 1, full: Math.max(10, seen * 3) };
    empty(bent);
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute('position', new THREE.BufferAttribute(new Float32Array(r.points.length), 3));
    geometry.setAttribute('color', new THREE.BufferAttribute(new Float32Array(r.points.length), 3));
    geometry.setIndex(r.triangles);
    const mesh = new THREE.Mesh(geometry, new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.75, side: THREE.DoubleSide }));
    mesh.renderOrder = 100;
    bent.add(mesh);
    const spot = new THREE.Mesh(new THREE.SphereGeometry(size * 0.006, 20, 14), new THREE.MeshBasicMaterial({ color: 0xffffff, depthTest: false, transparent: true }));
    const ring = new THREE.Mesh(new THREE.SphereGeometry(size * 0.0085, 20, 14), new THREE.MeshBasicMaterial({ color: 0x111111, depthTest: false, transparent: true }));
    ring.renderOrder = 111;
    spot.renderOrder = 112;
    bent.add(ring, spot);
    Object.assign(drawing, { mesh, spots: [ring, spot], lengths: lengths(r.moves) });
    paint();
    bend();
    ctx.deselect();
    ctx.arrange();
    drawCard();
  }

  function paint() {
    const r = results.get(drawing.id).result, color = new THREE.Color();
    const values = drawing.by === 'moves' ? drawing.lengths : r.stress;
    drawing.top = drawing.by === 'moves' ? r.most.value : r.worst?.value ?? 1;  // pressed spots go past the scale's end
    const colors = drawing.mesh.geometry.getAttribute('color');
    for (let i = 0; i < values.length; i++) rampAt(values[i] / (drawing.top || 1), color).toArray(colors.array, 3 * i);
    colors.needsUpdate = true;
  }

  function bend() {
    const r = results.get(drawing.id).result, { mesh, scale } = drawing;
    const at = mesh.geometry.getAttribute('position');
    for (let i = 0; i < r.points.length; i++) at.array[i] = r.points[i] + r.moves[i] * scale;
    at.needsUpdate = true;
    mesh.geometry.computeVertexNormals();
    mesh.geometry.computeBoundingSphere();
    // the mark follows the point it is on
    const spot = drawing.by === 'moves' ? r.most : r.worst;
    for (const s of drawing.spots) s.visible = !!spot;
    if (spot) {
      let best = 0, least = Infinity;
      for (let i = 0; i < r.points.length; i += 3) {
        const d = Math.hypot(r.points[i] - spot.point[0], r.points[i + 1] - spot.point[1], r.points[i + 2] - spot.point[2]);
        if (d < least) [least, best] = [d, i];
      }
      for (const s of drawing.spots) s.position.set(at.array[best], at.array[best + 1], at.array[best + 2]);
    }
    ctx.redraw();
  }

  function hideResult() {
    if (!drawing) return;
    drawing = undefined;
    empty(bent);
    card.hidden = true;
    ctx.arrange();
  }

  // while a result is shown, only the part to stay clear of is drawn beside the bent one
  function shows(name) {
    if (!drawing) return undefined;
    const t = file().tests.find(t => t.id === drawing.id);
    return !!t && name === t.clear;
  }

  // ---- the card over the model

  // the outcome in words: [ok, no or unsure, text]
  function verdict(t, r) {
    if (r.error) return ['bad', r.error];
    const room = r.room && (r.room.left === undefined ? `stays clear of the ${words(r.room.part)}` : r.room.left > 0 ? `${mm(r.room.left)} left to the ${words(r.room.part)}` : `reaches the ${words(r.room.part)}`);
    const cracks = r.worst?.value > file().materials[t.part]?.strength;
    const text = `Moves ${mm(r.most.value)}${room ? `, ${room}` : ''}${cracks ? ', but would crack first' : ''}`;
    const rule = t.limit !== undefined || t.clear !== undefined;
    return [r.passed === true ? 'met' : r.passed === false ? 'failed' : rule ? 'unsure' : 'plain', text];
  }

  function drawCard() {
    const { id, by, scale, full, top } = drawing, t = file().tests.find(t => t.id === id), entry = results.get(id), r = entry.result;
    const material = file().materials[t.part];
    const [kind, text] = verdict(t, r);
    const row = (label, value, title = '') => element('li', { title }, element('span', { textContent: label }), element('b', { textContent: value }));
    const was = (now, before) => before === undefined ? '' : ` (was ${mm(before)})`;
    const choose = (key, label) => element('button', { textContent: label, ariaPressed: by === key, onclick: () => { drawing.by = key; paint(); bend(); drawCard(); } });
    const slider = element('input', { type: 'range', min: 0, max: 100, step: 1, ariaLabel: 'How much the bend is enlarged' });
    const at = s => Math.round(100 * Math.sqrt(s / full));
    slider.value = at(scale);
    const times = element('b'), enlarged = element('small', { className: 'enlarged' });
    const say = () => {
      const s = drawing.scale, n = `${digits(s, s < 10 ? 1 : 0)}×`;
      times.textContent = n;
      enlarged.textContent = s > 1 ? `Exaggerated ${n}, really ${mm(r.most.value)}` : s === 1 ? 'Its real size' : s ? 'Less than it really bends' : 'Before the load';
      enlarged.classList.toggle('warn', s > 1);
    };
    say();
    slider.oninput = () => {
      drawing.scale = +slider.value === at(1) ? 1 : +(full * (slider.value / 100) ** 2).toPrecision(2);
      say();
      bend();
    };
    const share = r.worst && r.worst.value / material.strength;
    card.replaceChildren(
      element('header', {}, element('b', { textContent: t.name }), old(t, entry) && element('small', { textContent: 'before the last change' }),
        element('button', { textContent: '×', ariaLabel: 'Close', onclick: () => { hideResult(); draw(); } })),
      element('p', { className: kind, textContent: text }),
      element('ul', {}, ...[
        r.squeeze !== undefined && row('Jaws come closer by', mm(r.squeeze) + was(r.squeeze, entry.before?.squeeze)),
        row('Moves furthest', mm(r.most.value) + was(r.most.value, entry.before?.most?.value), 'At the white dot'),
        r.worst && row('Highest stress', `${mpa(r.worst.value)} of ${digits(material.strength, 0)} MPa`, `Away from what is held or pressed. ${material.name} takes about ${material.strength} MPa`),
      ].filter(Boolean)),
      ...r.notes.map(n => element('p', { className: 'warn', textContent: n })),
      element('div', { className: 'segments' }, choose('moves', 'Movement'), choose('stress', 'Stress')),
      element('div', { className: 'scale' }, element('span', { textContent: '0' }), element('i', { style: `background: linear-gradient(to right, ${ramp.map(c => `#${c.getHexString()}`).join(', ')})` }),
        element('span', { textContent: by === 'moves' ? mm(top) : `${mpa(top)} MPa` })),
      element('label', {}, 'Bend drawn', slider, times),
      enlarged,
      element('small', { textContent: `Good for comparing sizes, rough for when it breaks${share > 1 ? '' : ': a printed part is weaker across its layers'}. ${r.elements.toLocaleString('en')} pieces, ${digits(r.seconds, 0)} s.` }));
    card.hidden = false;
  }

  // ---- the panel

  const number = (value, set, props = {}) => {
    const input = element('input', { type: 'number', min: 0, step: 'any', ...props });
    input.value = value ?? '';
    input.onchange = () => {
      const n = input.value === '' ? undefined : Number(input.value);
      if (n === undefined ? !props.optional : !(n > 0)) { input.value = value ?? ''; return; }
      set(n);
      save();
    };
    return input;
  };
  const choice = (options, value, set, label) => {
    const select = element('select', { ariaLabel: label }, ...options.map(([v, text]) => element('option', { value: v, textContent: text })));
    select.value = value;
    select.onchange = () => { set(select.value); save(); };
    return select;
  };
  const line = (label, ...rest) => element('label', { className: 'line' }, element('span', { textContent: label }), ...rest);
  const button = (text, onclick, props = {}) => element('button', { textContent: text, onclick, ...props });

  function editor(t) {
    const r = results.get(t.id)?.result, unclear = new Set(r?.unclear ?? []);
    const parts = ctx.pieces().map(p => [p.name, words(p.name)]);
    if (!parts.some(([n]) => n === t.part)) parts.unshift([t.part, `${words(t.part)} (not in the model)`]);
    const others = parts.filter(([n]) => n !== t.part);
    const material = file().materials[t.part], preset = page.presets.find(p => same(p, material));
    const name = element('input', { type: 'text', value: t.name, ariaLabel: 'Name', onchange: () => { t.name = name.value.trim() || t.name; save(); } });
    const again = key => unclear.has(key) && button('Pick again', () => repick(key), { className: 'again', title: "It can't be found on the part as it is now" });
    const remove = action => button('×', () => { action(); save(); }, { className: 'remove', ariaLabel: 'Remove' });
    const setRadius = (p, v) => { p.at.radius = v; if (p.opposite) p.opposite.radius = v; };
    return element('div', { className: 'editor' },
      line('Name', name),
      line('Part', choice(parts, t.part, v => {
        // the places were on the other part
        Object.assign(t, { part: v, held: [], presses: [] });
        if (t.clear === v) delete t.clear;
        file().materials[v] ??= material ?? page.presets[0];
      }, 'Part')),
      line('Made of', choice([...page.presets.map(p => [p.name, p.name]), ['', 'Other…']], preset?.name ?? '', v => {
        file().materials[t.part] = v ? page.presets.find(p => p.name === v) : { ...(material ?? page.presets[0]), name: 'My material' };
      }, 'Made of')),
      ...(preset || !material ? [] : [
        line('Stiffness', number(material.stiffness, v => { material.stiffness = v; }), element('em', { textContent: 'MPa' })),
        line('Breaks at', number(material.strength, v => { material.strength = v; }), element('em', { textContent: 'MPa' })),
      ]),
      element('h3', { textContent: 'Pressed' }),
      ...t.presses.map((p, i) => element('div', { className: 'place press' },
        element('b', { textContent: p.opposite ? 'Bite, both sides' : p.at.radius ? 'Spot' : 'Whole face' }), again(`press ${i}`) || again(`opposite ${i}`), remove(() => t.presses.splice(i, 1)),
        line(p.opposite ? 'Each side' : 'Force', number(p.force, v => { p.force = v; }), element('em', { textContent: `N, ${digits(p.force / 9.81, p.force < 98 ? 1 : 0)} kg` })),
        p.at.radius && line('Spot width', number(2 * p.at.radius, v => setRadius(p, v / 2)), element('em', { textContent: 'mm' })),
        !p.opposite && line('Way', choice(directions, p.direction?.join(',') ?? '', v => { if (v) p.direction = v.split(',').map(Number); else delete p.direction; }, 'Direction')))),
      element('div', { className: 'buttons' }, button('+ Bite', () => press('bite')), button('+ Spot', () => press('spot')), button('+ Face', () => press('face'))),
      element('h3', { textContent: 'Held still' }),
      ...t.held.map((p, i) => element('div', { className: 'place held' }, element('b', { textContent: `Face ${i + 1}` }), again(`held ${i}`), remove(() => t.held.splice(i, 1)))),
      !t.held.length && element('p', { textContent: t.presses.length && t.presses.every(p => p.opposite) ? 'Nothing needed: the two sides of a bite hold it' : 'A press from one side needs a face that is held' }),
      element('div', { className: 'buttons' }, button('+ Held face', hold)),
      element('h3', { textContent: 'Passes when' }),
      line('Moves at most', number(t.limit, v => { if (v === undefined) delete t.limit; else t.limit = v; }, { optional: true, placeholder: 'any' }), element('em', { textContent: 'mm' })),
      line("Doesn't reach", choice([['', 'no rule'], ...others], t.clear ?? '', v => { if (v) t.clear = v; else delete t.clear; }, 'Part it must not reach')),
      element('label', { className: 'check', title: 'Half the size, so closer and several times slower' }, element('input', { type: 'checkbox', checked: !!t.fine, onchange: e => { if (e.target.checked) t.fine = true; else delete t.fine; save(); } }), 'Finer mesh'),
      element('div', { className: 'buttons' },
        button('Duplicate', () => {
          const copy = { ...structuredClone(t), id: `test-${Date.now().toString(36)}`, name: `${t.name} copy` };
          file().tests.splice(file().tests.indexOf(t) + 1, 0, copy);
          open = copy.id;
          save();
        }),
        button('Delete', () => { file().tests.splice(file().tests.indexOf(t), 1); results.delete(t.id); open = undefined; hideResult(); save(); })));
  }

  function draw() {
    if (!page) return;
    const tests = file().tests;
    panel.querySelector('small').textContent = tests.length || '';
    const typing = body.contains(document.activeElement) && document.activeElement.matches('input:not([type=checkbox])');
    if (typing && !pick && draw.for === open) { drawList(); return drawMarks(); }  // the field being typed in stays
    draw.for = open;
    const t = test();
    body.replaceChildren(...[
      page.error && element('p', { className: 'bad', textContent: page.error }),
      problem && element('p', { className: 'bad', textContent: problem }),
      (wanted || installing) && !ready() && installBox(),
      element('ul'),  // the tests down to the open one, its settings, and the others
      t && editor(t),
      t && element('ul'),
      !tests.length && element('p', { textContent: 'See how far a part bends when something presses or bites on it. Saved in simulation.json, so you can run it again after changing a size.' }),
      element('div', { className: 'buttons' }, button('New test', () => add(), { disabled: !!page.error }), tests.length > 1 && button('Run all', () => run(tests.filter(t => !lacks(t)).map(t => t.id)), { className: 'all' })),
    ].filter(Boolean));
    drawList();
    drawMarks();
  }

  // each test keeps its row, so that a click on its button counts when leaving a field redraws the list meanwhile
  const rows = new Map();
  function rowFor(id) {
    if (rows.has(id)) return rows.get(id);
    const go = button('Run', e => {
      e.stopPropagation();
      if (running?.id !== id) return run([id]);
      queue = [];
      ctx.post('/simulate/stop', {});
    });
    const li = element('li', { title: 'Click to see or change it' }, element('b'), go, element('small'));
    li.onclick = () => {
      problem = '';
      hideResult();
      open = open === id ? undefined : id;
      document.activeElement?.blur?.();
      if (open) showResult(id);
      draw();
    };
    rows.set(id, li);
    return li;
  }

  // the tests and how they came out; apart from the fields, so that it can change while one is typed in
  function drawList() {
    const [list, after] = body.querySelectorAll('ul');
    if (!list) return;
    const tests = file().tests, split = after ? tests.findIndex(t => t.id === open) + 1 : tests.length;
    const items = tests.map(t => {
      const entry = results.get(t.id), busy = running?.id === t.id, waiting = queue.includes(t.id);
      const [kind, text] = entry ? verdict(t, entry.result) : ['plain', lacks(t) || 'Not run yet'];
      const stale = entry && old(t, entry);
      const li = rowFor(t.id), [name, go, small] = li.children;
      li.className = `${busy ? 'busy' : stale ? 'stale' : kind}${t.id === open ? ' picked' : ''}`;
      name.textContent = t.name;
      go.textContent = busy ? 'Stop' : 'Run';
      go.disabled = !busy && (!!lacks(t) || !exact || !!running || !!installing);
      go.title = lacks(t) || (!exact ? 'Ready when the exact model is built' : '');
      small.textContent = busy ? `${running.step}…` : waiting ? 'Waiting' : stale ? `${text}. Changed since, run it again` : text;
      return li;
    });
    list.replaceChildren(...items.slice(0, split));
    after?.replaceChildren(...items.slice(split));
    const all = body.querySelector('.all');
    if (all) all.disabled = tests.every(lacks) || !exact || !!running || !!installing;
  }

  panel.addEventListener('toggle', () => { if (!panel.open) { cancel(); hideResult(); } drawMarks(); });

  // a new model is on screen: results stay, marked as from before it
  function model(next) {
    report = next;
    if (!page) load();
    if (drawing) { ctx.arrange(); drawCard(); }
    draw();
  }

  function state(next) {
    const could = exact;
    exact = !!next.testable;
    const was = version;
    version = JSON.stringify([next.code, next.report?.values.map(v => v.value)]);
    const now = next.simulating;
    if (running?.file) {
      if (now?.id === running.id) {
        if (now.step !== running.step) { running.step = now.step; drawList(); }
      } else finished();
    }
    if (next.installing && next.installing !== installing) { installing = next.installing; draw(); }
    else if (!next.installing && installing) installed();
    else if (wanted && exact && !could && ready() && !running) run(wanted);
    if (could !== exact || was !== version) { drawList(); if (drawing) drawCard(); }
  }

  // another project: nothing of this one is kept
  function reset() {
    cancel();
    hideResult();
    results.clear();
    [open, running, queue, problem, page] = [undefined, undefined, [], '', undefined];
    empty(marks);  // the new one's tests are read when its model is shown
  }

  load();
  return { bent, shows, showing: () => !!drawing, picking: () => !!pick, click, cancel, add, model, state, reset };
}
