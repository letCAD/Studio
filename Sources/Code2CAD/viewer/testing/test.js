// Tests of the parts: how far one bends when it is pressed or pinched. A test is set up here by clicking the model and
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
const mm = n => (n && Math.abs(n) < 0.001 ? 'under 0.001 mm' : `${Math.abs(n) < 0.1 ? digits(n, 3) : digits(n)} mm`);
const mpa = n => digits(n, n < 1 ? 2 : n < 10 ? 1 : 0);
// what a value says, whatever order the server wrote its keys in
const says = v =>
  JSON.stringify(v, (k, x) =>
    x && typeof x === 'object' && !Array.isArray(x)
      ? Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1)))
      : x,
  );
const same = (a, b) => says(a) === says(b);
const directions = [
  ['', 'Straight in'],
  ['1,0,0', 'Towards +X'],
  ['-1,0,0', 'Towards −X'],
  ['0,1,0', 'Towards +Y'],
  ['0,-1,0', 'Towards −Y'],
  ['0,0,1', 'Up, +Z'],
  ['0,0,-1', 'Down, −Z'],
];
// dark for nothing, yellow for the most; even steps to the eye, also without telling red from green
const ramp = ['#440154', '#414487', '#2a788e', '#22a884', '#7ad151', '#fde725'].map(c => new THREE.Color(c));
const rampAt = (t, into) => {
  const x = Math.min(Math.max(t, 0), 1) * (ramp.length - 1),
    i = Math.min(Math.floor(x), ramp.length - 2);
  return into.copy(ramp[i]).lerp(ramp[i + 1], x - i);
};

// ctx: { renderer, scene, plane, redraw, post, pieces(), bounds(), arrange(), deselect(), wrote(edit), look(edit), found(), show() }
export function testing(ctx) {
  const body = document.querySelector('#side-tests'),
    count = document.querySelector('#sides [data-side=tests] span'),
    card = document.querySelector('#result');
  const note = element('div', { id: 'test-note', role: 'status', hidden: true });
  ctx.renderer.domElement.parentElement.append(note);
  const root = new THREE.Group(); // drawn over the model: what holds and presses, and the bent part
  const marks = new THREE.Group(),
    bent = new THREE.Group();
  root.add(marks, bent);
  ctx.scene.add(root);

  let page; // what the server says: { file, error, tools, folder, install, installing, installFailure, presets }
  let saved; // simulation.json as the server has it
  let open; // the id of the test being looked at
  let editing = false; // its settings are shown, not only its row
  let options = false; // and the ones that are rarely changed
  let pick; // waiting for a click: { say, take(piece, hit) }
  let report; // of the model shown
  let version; // changes with the code and the sizes, unlike the report, which is another when only the checks are done
  let exact = false,
    running,
    queue = [];
  let problem = ''; // of saving or running
  let wanted; // the tests asked for while Gmsh or CalculiX is missing, run once they are installed
  let installing; // the step it is at
  const results = new Map(); // id: { result, version, settings, before }
  let drawing; // { id, by: 'moves' or 'stress', share: of the bend, 0 to 1, times: how much larger than real }
  const chosen = new Map(); // part: the material just written in its code, until the model is built with it

  const file = () => page.file;
  const test = () => page && file().tests.find(t => t.id === open);
  const pieceOf = name => ctx.pieces().find(p => p.name === name);

  // ---- what the parts are made of: in their code, or in simulation.json where the code has no place for it

  const inReport = name => [...(report?.parts ?? []), ...(report?.references ?? [])].find(p => p.name === name);
  const madeOf = name => chosen.get(name) ?? inReport(name)?.material ?? page?.file.materials[name];

  async function make(part, wanted) {
    // { code } of a ready one, or figures
    const own = {
      name: wanted.name,
      stiffness: wanted.stiffness,
      poisson: wanted.poisson,
      ...(wanted.strength && { strength: wanted.strength }),
    };
    const ready = page.presets.some(p => p.code === wanted.code);
    problem = '';
    const reply = await ctx
      .post('/material', { part, ...(ready ? { preset: wanted.code } : { custom: own }) })
      .catch(() => undefined);
    if (reply?.ok) {
      chosen.set(part, wanted);
      const edit = await reply.json();
      ctx.wrote(edit);
      if (file().materials[part]) {
        delete file().materials[part];
        save();
      }
      draw();
      return edit;
    }
    if (reply?.status === 404) {
      file().materials[part] = own;
      save();
    } else problem = reply ? await reply.text() : "The builder isn't running";
    draw();
  }

  // the ready ones, and one's own, which starts from the figures it has
  function materialChoice(part, own) {
    const now = madeOf(part),
      ready = now && page.presets.find(p => p.name === now.name && p.stiffness === now.stiffness);
    const select = element(
      'select',
      { ariaLabel: `What the ${words(part)} is made of` },
      !now && element('option', { value: '', textContent: 'Choose…' }),
      ...page.presets.map(p => element('option', { value: p.code, textContent: p.name })),
      element('option', {
        value: 'own',
        textContent: now && !ready ? (now.name === 'Custom' ? `${digits(now.stiffness)} MPa` : now.name) : 'Other…',
      }),
    );
    select.value = ready?.code ?? (now ? 'own' : '');
    select.onchange = async () => {
      if (select.value !== 'own')
        return make(
          part,
          page.presets.find(p => p.code === select.value),
        );
      const edit = await make(part, {
        name: 'Custom',
        stiffness: now?.stiffness ?? 2000,
        strength: now?.strength,
        poisson: now?.poisson ?? 0.35,
      });
      if (edit) own?.(edit);
    };
    return select;
  }

  // for the part's menu, once the server has said which there are
  const madeOfChoice = part =>
    page && report && inReport(part) ? materialChoice(part, edit => ctx.look(edit)) : undefined;

  // ---- simulation.json

  async function load() {
    const reply = await fetch('/simulation').catch(() => undefined);
    if (!reply?.ok) return; // an older viewer
    page = await reply.json();
    installing = page.installing;
    saved = structuredClone(page.file);
    ctx.found();
    draw();
  }

  let saving = Promise.resolve();
  function save() {
    draw();
    saving = saving.then(async () => {
      if (!page || same(saved, file())) return;
      const next = structuredClone(file());
      const reply = await ctx.post('/simulation', { old: saved, new: next }).catch(() => undefined);
      if (reply?.ok) {
        saved = next;
        problem = '';
        return;
      }
      problem =
        reply?.status === 409
          ? 'simulation.json was changed elsewhere, so it was read again'
          : 'The change could not be saved';
      if (reply?.status === 409) await load();
      else draw();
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
    draw();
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
    const { piece, hit } = found,
      want = pick;
    if (piece.name !== want.part) {
      note.textContent = `That is the ${words(piece.name)}. ${want.say} of the ${words(want.part)}: turn, cut or hide what is in front`;
      return;
    }
    const point = piece.solid.worldToLocal(hit.point.clone()),
      normal = hit.face.normal.clone();
    pick = undefined;
    note.hidden = true;
    ctx.renderer.domElement.style.cursor = '';
    want.take(place(piece, point, normal), piece, point, normal);
  }

  const round = v => v.toArray().map(n => +n.toFixed(4));
  const place = (piece, point, normal, radius) => ({
    point: round(point),
    normal: round(normal),
    box: [round(piece.box.min), round(piece.box.max)],
    ...(radius && { radius }),
  });

  // where the other side is: straight through the part and out of its far side, along an axis when the surface nearly faces one
  function opposite(piece, point, normal, radius) {
    const way = normal.clone().negate();
    for (const axis of ['x', 'y', 'z'])
      if (Math.abs(way[axis]) > 0.97) way.set(0, 0, 0)[axis] = Math.sign(-normal[axis]);
    const ray = new THREE.Raycaster(piece.solid.localToWorld(point.clone()).addScaledVector(way, -0.01), way);
    const far = ray
      .intersectObject(piece.solid, false)
      .filter(h => h.face.normal.dot(way) > 0.3)
      .at(-1);
    return far && place(piece, piece.solid.worldToLocal(far.point.clone()), far.face.normal, radius);
  }

  // where a place is on the part as it is now, as the server works it out
  function now(p) {
    const box = pieceOf(test().part)?.box;
    if (!box) return new THREE.Vector3(...p.point);
    const [low, high] = p.box,
      a = box.min.toArray(),
      b = box.max.toArray();
    return new THREE.Vector3(
      ...p.point.map((v, i) =>
        high[i] - low[i] > 1e-6 ? a[i] + ((v - low[i]) / (high[i] - low[i])) * (b[i] - a[i]) : v + a[i] - low[i],
      ),
    );
  }

  // ---- changing a test

  function add(part) {
    const pieces = ctx.pieces();
    part ??= (pieces.find(p => report?.parts.some(r => r.name === p.name)) ?? pieces[0])?.name;
    if (!page || !part) return;
    const blank = file().tests.find(t => !t.presses.length && !t.held.length); // one begun and left is gone on with
    if (blank) {
      if (blank.part !== part) {
        blank.part = part;
        delete blank.clear;
      }
    } else {
      file().tests.push({ id: `test-${Date.now().toString(36)}`, name: free(), part, held: [], presses: [] });
    }
    [open, editing, options] = [(blank ?? file().tests.at(-1)).id, true, false];
    ctx.show();
    hideResult();
    save();
    body.querySelector('.editor')?.scrollIntoView({ block: 'start' });
  }

  // what a test needs before it can run
  const lacks = t =>
    !madeOf(t.part)
      ? 'Choose what it is made of'
      : !t.presses.length
        ? 'Nothing presses on it yet'
        : !t.held.length && !t.presses.every(p => p.opposite)
          ? 'Needs a face that is held'
          : '';

  function hold() {
    const t = test();
    ask(
      t.held.length || t.presses.every(p => p.opposite)
        ? 'Click a face that is held still'
        : 'Now click a face that is held still',
      t.part,
      p => {
        t.held.push(p);
        save();
      },
    );
  }

  function press(kind) {
    const t = test(),
      radius = 3,
      force = t.presses[0]?.force ?? 100;
    const say = {
      pinch: 'Click one side, the other is found for you',
      spot: 'Click the spot to press',
      face: 'Click the face to press',
    }[kind];
    ask(say, t.part, (p, piece, point, normal) => {
      if (kind === 'face') t.presses.push({ at: p, force });
      else if (kind === 'spot') t.presses.push({ at: { ...p, radius }, force });
      else {
        const other = opposite(piece, point, normal, radius);
        if (other) t.presses.push({ at: { ...p, radius }, opposite: other, force });
        else problem = 'There is nothing on the other side of that point to press on';
      }
      save();
      if (kind !== 'pinch' && !t.held.length) hold(); // pressed from one side, it needs something to push against
    });
  }

  // a place that isn't found any more, clicked again
  function repick(name) {
    const t = test(),
      [kind, n] = name.split(' ');
    ask('Click the place again', t.part, p => {
      const old = kind === 'held' ? t.held[n] : kind === 'press' ? t.presses[n].at : t.presses[n].opposite;
      const next = { ...p, ...(old.radius && { radius: old.radius }) };
      if (kind === 'held') t.held[n] = next;
      else if (kind === 'press') t.presses[n].at = next;
      else t.presses[n].opposite = next;
      const last = results.get(t.id);
      if (last?.result.unclear) last.result.unclear = last.result.unclear.filter(u => u !== name);
      save();
    });
  }

  // ---- running

  // ---- Gmsh and CalculiX, asked for only when a test is run without them

  const ready = () => !!(page.tools.gmsh && page.tools.ccx);

  let slow; // it has taken long enough to say what may hold it up

  async function install() {
    installing = 'Starting';
    slow = false;
    setTimeout(() => {
      if (installing) {
        slow = true;
        draw();
      }
    }, 45000);
    draw();
    const reply = await ctx.post('/simulation/install', {}).catch(() => undefined);
    if (reply?.ok) return; // /state says when it's done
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
    if (exact) return run(wanted); // otherwise as soon as the exact model is there
  }

  function installBox() {
    const missing = [!page.tools.gmsh && 'Gmsh', !page.tools.ccx && 'CalculiX'].filter(Boolean),
      both = missing.length > 1;
    const why = [
      !page.tools.gmsh && 'Gmsh cuts the part into small pieces',
      !page.tools.ccx && 'CalculiX works out how they bend',
    ]
      .filter(Boolean)
      .join(', ');
    const from = [
      !page.tools.gmsh && "Gmsh from its makers' package on PyPI",
      !page.tools.ccx && 'CalculiX from conda-forge',
    ]
      .filter(Boolean)
      .join(', ');
    const say = (text, props = {}) => element('p', { textContent: text, ...props });
    const buttons = (...all) => element('div', { className: 'buttons' }, ...all);
    if (installing)
      return element(
        'div',
        { className: 'install' },
        ...[
          say(`${installing}…`, { className: 'step' }),
          say(wanted ? 'The test runs by itself after this. It takes a minute or so.' : 'It takes a minute or so.'),
          slow &&
            say(
              "It's taking long. If you use a firewall, such as LuLu or Little Snitch, it may be asking whether micromamba, which fetches CalculiX, may connect. Look for its window.",
            ),
          buttons(
            button('Stop', () => {
              wanted = undefined;
              ctx.post('/simulation/install/stop', {});
            }),
          ),
        ].filter(Boolean),
      );
    const later = button('Not now', () => {
      wanted = undefined;
      draw();
    });
    if (page.installFailure)
      return element(
        'div',
        { className: 'install' },
        say(`${missing.join(' and ')} couldn't be installed:`),
        element('code', { textContent: page.installFailure }),
        say('Try again, or paste this in Terminal and press Run after it:'),
        element('code', { textContent: page.install }),
        buttons(
          button('Try again', install),
          button('Copy', () => navigator.clipboard.writeText(page.install)),
          later,
        ),
      );
    return element(
      'div',
      { className: 'install' },
      say(
        `Running a test needs ${missing.join(' and ')}, ${both ? 'two free programs' : 'a free program'} apart from Studio. ${why}.`,
      ),
      say(
        `Install ${both ? 'them' : 'it'} now? ${from}, about ${both ? 160 : page.tools.gmsh ? 30 : 125} MB in ${page.folder}`,
      ),
      buttons(button('Install and run', install, { className: 'primary' }), later),
    );
  }

  // asked of the settings alone: a new name doesn't make a result old, nor does the size of a face written after a run
  const settings = t =>
    says(
      JSON.parse(
        JSON.stringify([t.part, t.presses, t.held, t.limit, t.clear, t.fine, t.supports, file().materials], (k, v) =>
          k === 'area' ? undefined : v,
        ),
      ),
    );
  const old = (t, r) => r.version !== version || r.settings !== settings(t);

  async function run(ids) {
    problem = '';
    if (ids.includes(open)) editing = false; // its row says how it goes
    await saving;
    if (!ready()) await load(); // they may have been installed since
    if (!ready()) {
      wanted = ids;
      page.installFailure = undefined;
      return draw();
    }
    wanted = undefined;
    queue = [...ids];
    await next();
  }

  async function next() {
    const id = queue.shift(),
      t = page && file().tests.find(t => t.id === id);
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

  // a first, rough answer, or a closer one while the run goes on
  async function closer(asked) {
    const reply = await fetch(asked.file).catch(() => undefined);
    const result = reply?.ok && (await reply.json().catch(() => undefined));
    const t = file().tests.find(t => t.id === asked.id);
    if (!result || !t || running !== asked) return;
    keep(t, asked, result);
    if (!pick && (result.step === 1 ? open === t.id || !editing : drawing?.id === t.id)) {
      look(t);
      showResult(t.id);
    }
    draw();
  }

  // a test that ran, folded unless it was opened meanwhile or something of it must be answered first
  function look(t, result) {
    if (open !== t.id) [open, editing, options] = [t.id, false, false];
    if (result?.unclear?.length || result?.bare?.length) editing = true;
  }

  // beside it stays the last result of the run before
  function keep(t, asked, result) {
    if (!asked.kept) {
      asked.kept = true;
      asked.last = results.get(t.id)?.result;
    }
    results.set(t.id, {
      result,
      version: asked.version,
      settings: asked.settings,
      before: asked.last?.error ? undefined : asked.last,
    });
  }

  // no closer answer: the one there is does
  function stop() {
    if (!running?.answers) queue = [];
    ctx.post('/simulate/stop', {});
  }

  async function finished() {
    const done = running;
    running = undefined;
    const reply = await fetch(done.file).catch(() => undefined);
    const result = reply?.ok ? await reply.json() : { error: 'It stopped without an answer' };
    const t = file().tests.find(t => t.id === done.id);
    if (t && result.error !== 'Stopped') {
      const seen = !done.kept || drawing?.id === t.id; // not closed since the first answer
      keep(t, done, result);
      if (!result.error) {
        // the size of each whole face, to notice when another one is found later
        t.held.forEach((p, i) => {
          if (!p.radius) p.area ??= +result.held[i].area.toFixed(3);
        });
        t.presses.forEach((p, i) => {
          if (!p.at.radius) p.at.area ??= +result.presses[i].area.toFixed(3);
        });
      }
      if (seen && !pick && (open === t.id || !editing)) {
        look(t, result);
        if (!result.error) showResult(t.id);
      }
    }
    save();
    if (queue.length) next();
  }

  // ---- drawing on the model

  function empty(group) {
    for (const o of [...group.children]) {
      group.remove(o);
      o.traverse(c => {
        c.geometry?.dispose();
        c.material?.map?.dispose();
        c.material?.dispose();
      });
    }
  }

  function arrow(tip, way, color, length) {
    const material = new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true, opacity: 0.9 });
    const head = new THREE.Mesh(
      new THREE.ConeGeometry(length * 0.12, length * 0.32, 20).translate(0, -length * 0.16, 0),
      material,
    );
    const shaft = new THREE.Mesh(
      new THREE.CylinderGeometry(length * 0.035, length * 0.035, length * 0.7, 12).translate(0, -length * 0.65, 0),
      material.clone(),
    );
    const group = new THREE.Group();
    group.add(head, shaft);
    group.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), way.clone().normalize());
    group.position.copy(tip);
    group.traverse(o => {
      o.renderOrder = 110;
    });
    return group;
  }

  // a disc of the spot's size on the surface
  function disc(at, normal, radius, color) {
    const mesh = new THREE.Mesh(
      new THREE.CircleGeometry(radius, 40),
      new THREE.MeshBasicMaterial({
        color,
        side: THREE.DoubleSide,
        depthTest: false,
        transparent: true,
        opacity: 0.45,
      }),
    );
    mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 0, 1), normal.clone().normalize());
    mesh.position.copy(at);
    mesh.renderOrder = 109;
    return mesh;
  }

  function drawMarks() {
    empty(marks);
    const t = !body.hidden && test();
    if (t && pieceOf(t.part)) {
      const length = ctx.bounds().getSize(new THREE.Vector3()).length() * 0.12;
      const dot = length * 0.12;
      for (const p of t.held) marks.add(disc(now(p), new THREE.Vector3(...p.normal), p.radius ?? dot * 1.6, 0x2563eb));
      for (const p of t.presses) {
        const at = now(p.at),
          normal = new THREE.Vector3(...p.at.normal),
          other = p.opposite && now(p.opposite);
        const way = other
          ? other.clone().sub(at)
          : p.direction
            ? new THREE.Vector3(...p.direction)
            : normal.clone().negate();
        marks.add(disc(at, normal, p.at.radius ?? dot * 1.6, 0xe11d1d), arrow(at, way, 0xe11d1d, length));
        if (other)
          marks.add(
            disc(other, new THREE.Vector3(...p.opposite.normal), p.opposite.radius, 0xe11d1d),
            arrow(other, way.clone().negate(), 0xe11d1d, length),
          );
      }
    }
    marks.traverse(o => {
      if (o.material) o.material.clippingPlanes = null;
    });
    ctx.redraw();
  }

  const lengths = moves =>
    Float32Array.from({ length: moves.length / 3 }, (_, i) =>
      Math.hypot(moves[3 * i], moves[3 * i + 1], moves[3 * i + 2]),
    );

  function showResult(id, by = drawing?.by ?? 'moves') {
    const r = results.get(id)?.result;
    if (!r || r.error) return hideResult();
    const size = ctx.bounds().getSize(new THREE.Vector3()).length();
    // As it really is at first: enlarged, it can seem to reach a part that it doesn't
    const { share, times } = drawing?.id === id ? drawing : { share: 1, times: 1 };
    drawing = { id, by, share, times };
    empty(bent);
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute('position', new THREE.BufferAttribute(new Float32Array(r.points.length), 3));
    geometry.setAttribute('color', new THREE.BufferAttribute(new Float32Array(r.points.length), 3));
    geometry.setIndex(r.triangles);
    const mesh = new THREE.Mesh(
      geometry,
      new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.75, side: THREE.DoubleSide }),
    );
    mesh.renderOrder = 100;
    bent.add(mesh);
    // the parts that hold it, drawn with it
    const all = [{ r, mesh }];
    for (const s of r.supports) {
      const shape = new THREE.BufferGeometry();
      for (const name of ['position', 'color'])
        shape.setAttribute(name, new THREE.BufferAttribute(new Float32Array(s.points.length), 3));
      shape.setIndex(s.triangles);
      const other = new THREE.Mesh(shape, mesh.material.clone());
      other.renderOrder = 100;
      bent.add(other);
      all.push({ r: s, mesh: other });
    }
    const spot = new THREE.Mesh(
      new THREE.SphereGeometry(size * 0.006, 20, 14),
      new THREE.MeshBasicMaterial({ color: 0xffffff, depthTest: false, transparent: true }),
    );
    const ring = new THREE.Mesh(
      new THREE.SphereGeometry(size * 0.0085, 20, 14),
      new THREE.MeshBasicMaterial({ color: 0x111111, depthTest: false, transparent: true }),
    );
    ring.renderOrder = 111;
    spot.renderOrder = 112;
    bent.add(ring, spot);
    Object.assign(drawing, { mesh, spots: [ring, spot], all: all.map(a => ({ ...a, lengths: lengths(a.r.moves) })) });
    paint();
    bend();
    ctx.deselect();
    ctx.arrange();
    drawCard();
  }

  function paint() {
    const r = results.get(drawing.id).result,
      color = new THREE.Color();
    drawing.top = drawing.by === 'moves' ? r.most.value : (r.worst?.value ?? 1); // pressed spots go past the scale's end
    for (const { r, mesh, lengths } of drawing.all) {
      const colors = mesh.geometry.getAttribute('color'),
        values = drawing.by === 'moves' ? lengths : r.stress;
      for (let i = 0; i < values.length; i++)
        rampAt(values[i] / (drawing.top || 1), color).toArray(colors.array, 3 * i);
      colors.needsUpdate = true;
    }
  }

  function bend() {
    const r = results.get(drawing.id).result,
      { mesh } = drawing,
      scale = drawing.share * drawing.times;
    const at = mesh.geometry.getAttribute('position');
    for (const { r, mesh } of drawing.all) {
      const at = mesh.geometry.getAttribute('position');
      for (let i = 0; i < r.points.length; i++) at.array[i] = r.points[i] + r.moves[i] * scale;
      at.needsUpdate = true;
      mesh.geometry.computeVertexNormals();
      mesh.geometry.computeBoundingSphere();
    }
    // the mark follows the point it is on
    const spot = drawing.by === 'moves' ? r.most : r.worst;
    for (const s of drawing.spots) s.visible = !!spot;
    if (spot) {
      let best = 0,
        least = Infinity;
      for (let i = 0; i < r.points.length; i += 3) {
        const d = Math.hypot(
          r.points[i] - spot.point[0],
          r.points[i + 1] - spot.point[1],
          r.points[i + 2] - spot.point[2],
        );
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

  // while a result is shown, only the part to stay clear of is drawn beside the bent ones
  function shows(name) {
    if (!drawing) return undefined;
    const t = file().tests.find(t => t.id === drawing.id);
    return !!t && name === t.clear && !results.get(t.id).result.supports.some(s => s.part === name);
  }

  // ---- the card over the model

  // the outcome in words: [ok, no or unsure, text]
  function verdict(t, r) {
    if (r.error) return ['bad', r.error];
    const room =
      r.room &&
      (r.room.left === undefined
        ? `stays clear of the ${words(r.room.part)}`
        : r.room.left > 0
          ? `${mm(r.room.left)} left to the ${words(r.room.part)}`
          : `reaches the ${words(r.room.part)}`);
    const cracks = r.worst?.value > madeOf(t.part)?.strength;
    const held = r.supports.length ? `, held by the ${r.supports.map(s => words(s.part)).join(' and the ')}` : '';
    const text = `Moves ${mm(r.most.value)}${held}${room ? `, ${room}` : ''}${cracks ? ', but would crack first' : ''}`;
    const rule = t.limit !== undefined || t.clear !== undefined;
    return [r.passed === true ? 'met' : r.passed === false ? 'failed' : rule ? 'unsure' : 'plain', text];
  }

  // how sure the answer is, in words
  function settled(r) {
    const percent = n => (n < 0.01 ? 'less than 1%' : `${Math.ceil(n * 100 - 1e-9)}%`);
    if (running?.id === drawing.id && r.settled === undefined)
      return [
        '',
        r.change === undefined ? 'A first, rough answer' : `${percent(r.change)} from the answer before`,
        `${running.step}…`,
      ];
    if (r.settled && r.corner) return ['', `The movement settled within ${percent(r.change)}, the stress can't`];
    if (r.settled) return ['met', `Settled within ${percent(r.change)}`];
    return [
      'unsure',
      r.change === undefined
        ? 'Not settled: only a first, rough answer'
        : `Not settled: ${percent(r.change)} from the answer before`,
    ];
  }

  // while closer answers follow, the step under way
  function say() {
    const at = card.querySelector('.settled');
    if (!at) return;
    const [kind, text, step] = settled(results.get(drawing.id).result);
    at.className = `settled ${kind}`;
    at.replaceChildren(
      ...[
        element('span', { textContent: text }),
        step && element('small', { textContent: step }),
        step && button('Stop here', stop, { title: 'Keep this answer' }),
      ].filter(Boolean),
    );
  }

  function drawCard() {
    const { id, by, top } = drawing,
      t = file().tests.find(t => t.id === id),
      entry = results.get(id),
      r = entry.result;
    const material = madeOf(t.part) ?? { name: 'It' };
    const [kind, text] = verdict(t, r);
    const row = (label, value, title = '') =>
      element('li', { title }, element('span', { textContent: label }), element('b', { textContent: value }));
    const was = (now, before) => (before === undefined ? '' : ` (was ${mm(before)})`);
    const choose = (key, label) =>
      element('button', {
        textContent: label,
        ariaPressed: by === key,
        onclick: () => {
          drawing.by = key;
          paint();
          bend();
          drawCard();
        },
      });
    // from the part before the load to the full bend, and how much larger than real it is drawn
    const slider = element('input', {
      type: 'range',
      min: 0,
      max: 100,
      step: 1,
      ariaLabel: 'How much of the bend is drawn',
    });
    slider.value = 100 * drawing.share;
    const at = element('b'),
      enlarged = element('small', { className: 'enlarged' });
    const drawn = () => {
      const { share, times } = drawing,
        real = mm(r.most.value * share);
      at.textContent = real;
      slider.style.setProperty('--at', `${100 * share}%`);
      slider.setAttribute('aria-valuetext', real);
      enlarged.textContent = times > 1 ? `Drawn ${times}× larger than it really bends` : 'Drawn at its real size';
      enlarged.classList.toggle('warn', times > 1);
    };
    drawn();
    slider.oninput = () => {
      drawing.share = slider.value / 100;
      drawn();
      bend();
    };
    const enlarge = [1, 2, 4, 8].map(n =>
      element('button', {
        textContent: `${n}×`,
        ariaPressed: drawing.times === n,
        onclick: () => {
          drawing.times = n;
          enlarge.forEach(b => {
            b.ariaPressed = b.textContent === `${n}×`;
          });
          drawn();
          bend();
        },
      }),
    );
    const share = r.worst && material.strength ? r.worst.value / material.strength : 0;
    const newtons = n => `${digits(n, n < 10 ? 1 : 0)} N, ${digits(n / 9.81, n < 98 ? 1 : 0)} kg`;
    const of = (value, strength) => `${mpa(value)}${strength ? ` of ${digits(strength, 0)}` : ''} MPa`;
    card.replaceChildren(
      element(
        'header',
        {},
        element('b', { textContent: title(t) }),
        old(t, entry) && element('small', { textContent: 'before the last change' }),
        element('button', {
          textContent: '×',
          ariaLabel: 'Close',
          onclick: () => {
            hideResult();
            draw();
          },
        }),
      ),
      element('p', { className: kind, textContent: text }),
      element('div', { className: 'settled' }),
      element(
        'div',
        { className: 'bend' },
        element('span', {}, 'Bend', at),
        slider,
        element(
          'div',
          { className: 'segments', role: 'group', ariaLabel: 'How much larger than real the bend is drawn' },
          ...enlarge,
        ),
        enlarged,
      ),
      element('div', { className: 'segments' }, choose('moves', 'Movement'), choose('stress', 'Stress')),
      element(
        'div',
        { className: 'scale' },
        element('span', { textContent: '0' }),
        element('i', {
          style: `background: linear-gradient(to right, ${ramp.map(c => `#${c.getHexString()}`).join(', ')})`,
        }),
        element('span', { textContent: by === 'moves' ? mm(top) : `${mpa(top)} MPa` }),
      ),
      element(
        'ul',
        {},
        ...[
          r.squeeze !== undefined && row('Sides come closer by', mm(r.squeeze) + was(r.squeeze, entry.before?.squeeze)),
          row('Moves furthest', mm(r.most.value) + was(r.most.value, entry.before?.most?.value), 'At the white dot'),
          r.worst &&
            row(
              'Highest stress',
              of(r.worst.value, material.strength),
              `Away from what is held or pressed.${material.strength ? ` ${material.name} takes about ${material.strength} MPa` : ''}`,
            ),
          ...r.supports.map(s =>
            element(
              'li',
              {
                className: 'part',
                title: 'What it takes of the load, how much closer its pushed sides come, and its highest stress',
              },
              element('b', { textContent: words(s.part) }),
              element('b', { textContent: newtons(s.force) }),
              element('small', {
                textContent: [`Squashed by ${mm(s.squash)}`, s.worst && `stress ${of(s.worst.value, s.strength)}`]
                  .filter(Boolean)
                  .join(', '),
              }),
            ),
          ),
        ].filter(Boolean),
      ),
      ...r.notes.map(n => element('p', { className: 'warn', textContent: n })),
      element('small', {
        textContent: `Good for comparing sizes, rough for when it breaks${share > 1 ? '' : ': a printed part is weaker across its layers'}. ${r.elements.toLocaleString('en')} pieces, ${digits(r.seconds, 0)} s.`,
      }),
    );
    card.hidden = false;
    say();
  }

  // ---- the panel

  const number = (value, set, props = {}) => {
    const input = element('input', { type: 'number', min: 0, step: 'any', ...props });
    input.value = value ?? '';
    input.onchange = () => {
      const n = input.value === '' ? undefined : Number(input.value);
      if (n === undefined ? !props.optional : !(n > 0)) {
        input.value = value ?? '';
        return;
      }
      set(n);
      save();
    };
    return input;
  };
  const choice = (options, value, set, label) => {
    const select = element(
      'select',
      { ariaLabel: label },
      ...options.map(([v, text]) => element('option', { value: v, textContent: text })),
    );
    select.value = value;
    select.onchange = () => {
      set(select.value);
      save();
    };
    return select;
  };
  const line = (label, ...rest) =>
    element('label', { className: 'line' }, element('span', { textContent: label }), ...rest);
  const button = (text, onclick, props = {}) => element('button', { textContent: text, onclick, ...props });

  // of a material of one's own
  const figures = (part, m) => [
    line(
      'Stiffness',
      number(m.stiffness, v => {
        make(part, { ...m, code: undefined, stiffness: v });
      }),
      element('em', { textContent: 'MPa' }),
    ),
    line(
      'Breaks at',
      number(
        m.strength,
        v => {
          make(part, { ...m, code: undefined, strength: v });
        },
        { optional: true, placeholder: 'not known' },
      ),
      element('em', { textContent: 'MPa' }),
    ),
  ];

  // The other parts that hold the tested one. The ones it bends into are found by the run; here each can be glued or left out
  function supporters(t, r) {
    const found = [...(r?.supports ?? []).map(s => s.part), ...(r?.bare ?? [])];
    const names = [...new Set([...found, ...Object.keys(t.supports ?? {})])];
    const set = (name, how) => {
      t.supports = { ...t.supports, [name]: how };
      if (!how) delete t.supports[name];
      if (!Object.keys(t.supports).length) delete t.supports;
    };
    const rest = ctx
      .pieces()
      .map(p => p.name)
      .filter(n => n !== t.part && !names.includes(n));
    return [
      ...names.map(name => {
        const material = madeOf(name),
          out = t.supports?.[name] === 'out';
        const own = material && !page.presets.some(p => p.name === material.name && p.stiffness === material.stiffness);
        return element(
          'div',
          { className: `place support${out ? ' out' : ''}` },
          element('b', { textContent: pieceOf(name) ? words(name) : `${words(name)} (not in the model)` }),
          choice(
            [
              ['', 'Loose'],
              ['glued', 'Glued'],
              ['out', 'Left out'],
            ],
            t.supports?.[name] ?? '',
            v => set(name, v),
            `How the ${words(name)} holds it`,
          ),
          !out && line('Made of', materialChoice(name)),
          ...(!out && own ? figures(name, material) : []),
          !out &&
            !material &&
            element('p', {
              className: 'bad',
              textContent: 'It is in the way: say what it is made of, or leave it out',
            }),
        );
      }),
      !names.length &&
        element('p', {
          textContent:
            r && !r.error ? "It doesn't bend into any other part" : 'Parts it bends into are found when the test runs',
        }),
      rest.length > 0 &&
        element(
          'div',
          { className: 'buttons' },
          choice(
            [['', '+ Glued part'], ...rest.map(n => [n, words(n)])],
            '',
            v => {
              if (v) set(v, 'glued');
            },
            'Add a part that is glued',
          ),
        ),
    ].filter(Boolean);
  }

  // ---- a test in words: its own name, or what happens in it

  const unnamed = t => !t.name || /^Test \d+$/.test(t.name);
  function title(t) {
    if (!unnamed(t)) return t.name;
    const part = words(t.part),
      start = part[0].toUpperCase() + part.slice(1);
    const loads = t.presses.map(
      p => `${p.opposite ? 'pinched' : 'pushed'} at ${digits(p.force, p.force < 10 ? 1 : 0)} N`,
    );
    return !loads.length
      ? start
      : `${start}, ${loads.length > 2 ? `pressed in ${loads.length} places` : loads.join(' and ')}`;
  }

  // the rarely changed settings that count in this test, said while they are folded away
  function inEffect(t, r) {
    const how = t.supports ?? {},
      name = words,
      loose = (r?.supports ?? []).filter(s => !how[s.part]).map(s => words(s.part));
    return [
      ...t.presses.filter(p => p.at.radius && p.at.radius !== 3).map(p => `${digits(2 * p.at.radius)} mm wide`),
      ...t.presses
        .filter(p => p.direction && !p.opposite)
        .map(
          p =>
            `pushed ${(directions.find(([v]) => v === p.direction.join(','))?.[1] ?? 'at an angle').replace(/^[TUD]/, c => c.toLowerCase())}`,
        ),
      loose.length && `held up by the ${loose.join(' and the ')}`,
      ...Object.entries(how).map(([n, v]) => (v === 'out' ? `${name(n)} left out` : `${name(n)} glued`)),
      t.limit !== undefined && `moves at most ${digits(t.limit)} mm`,
      t.clear && `must not reach the ${name(t.clear)}`,
    ].filter(Boolean);
  }

  // Only what is needed, one question after the other: the part and what happens to it, where, what holds it, and what it
  // is made of if the code doesn't say. The rest has a default, and is behind Options
  function editor(t) {
    const r = results.get(t.id)?.result,
      unclear = new Set(r?.unclear ?? []);
    const parts = ctx.pieces().map(p => [p.name, words(p.name)]);
    if (!parts.some(([n]) => n === t.part)) parts.unshift([t.part, `${words(t.part)} (not in the model)`]);
    const material = madeOf(t.part),
      own = material && !page.presets.some(p => p.name === material.name && p.stiffness === material.stiffness);
    const again = key =>
      unclear.has(key) &&
      button('Pick again', () => repick(key), {
        className: 'again',
        title: "It can't be found on the part as it is now",
      });
    const remove = (what, action) =>
      button(
        '×',
        () => {
          action();
          save();
        },
        { className: 'remove', ariaLabel: `Remove ${what}`, title: 'Remove' },
      );
    const load = (kind, name, say) =>
      element(
        'button',
        { onclick: () => press(kind) },
        element('b', { textContent: name }),
        element('small', { textContent: say }),
      );
    const waiting =
      pick &&
      element('div', { className: 'waiting' }, element('p', { textContent: `${pick.say}.` }), button('Cancel', cancel));
    const both = !!t.presses.length && t.presses.every(p => p.opposite);
    // found by the run, and it can't go on without knowing what they are made of
    const unknown = (r?.bare ?? []).filter(n => t.supports?.[n] !== 'out' && !madeOf(n));
    return element(
      'div',
      { className: 'editor' },
      line(
        'Part',
        choice(
          parts,
          t.part,
          v => {
            // the places were on the other part
            Object.assign(t, { part: v, held: [], presses: [] });
            delete t.supports;
            if (t.clear === v) delete t.clear;
          },
          'Part',
        ),
      ),
      ...t.presses.map((p, i) =>
        element(
          'div',
          { className: 'place press' },
          element('b', { textContent: p.opposite ? 'Pinched' : p.at.radius ? 'Pushed on a spot' : 'Pushed on a face' }),
          again(`press ${i}`) || again(`opposite ${i}`),
          remove('it', () => t.presses.splice(i, 1)),
          line(
            p.opposite ? 'Each side' : 'Force',
            number(p.force, v => {
              p.force = v;
            }),
            element('em', { textContent: `N, ${digits(p.force / 9.81, p.force < 98 ? 1 : 0)} kg` }),
          ),
        ),
      ),
      ...t.held.map((p, i) =>
        element(
          'div',
          { className: 'place held' },
          element('b', { textContent: t.held.length > 1 ? `Held still, face ${i + 1}` : 'Held still' }),
          again(`held ${i}`),
          remove('it', () => t.held.splice(i, 1)),
        ),
      ),
      waiting,
      !pick &&
        !t.presses.length &&
        element(
          'div',
          { className: 'loads', role: 'group', ariaLabel: 'What happens to it' },
          load('pinch', 'Pinch', 'Squeezed from two sides'),
          load('spot', 'Push a spot', 'From one side, like a finger'),
          load('face', 'Push a face', 'From one side, spread over it'),
        ),
      !pick &&
        !!t.presses.length &&
        !both &&
        !t.held.length &&
        element(
          'div',
          { className: 'need' },
          element('p', { textContent: 'Which face is held still?' }),
          button('Pick it', hold),
        ),
      !!t.presses.length &&
        !material &&
        element(
          'div',
          { className: 'need' },
          element('p', { textContent: `What is the ${words(t.part)} made of?` }),
          materialChoice(t.part),
        ),
      ...unknown.map(n =>
        element(
          'div',
          { className: 'need' },
          element('p', { textContent: `It bends into the ${words(n)}. What is that made of?` }),
          materialChoice(n),
          button('Leave it out', () => {
            t.supports = { ...t.supports, [n]: 'out' };
            save();
          }),
        ),
      ),
      !!t.presses.length &&
        material &&
        element('p', {
          className: 'made',
          textContent: `Made of ${own && material.name === 'Custom' ? `a material of ${digits(material.stiffness)} MPa` : material.name}`,
        }),
      t.presses.length || !unnamed(t) || inEffect(t, r).length
        ? more(t, r, own && material)
        : !pick && element('div', { className: 'buttons' }, discard(t, 'Cancel')),
    );
  }

  const discard = (t, text) =>
    button(text, () => {
      cancel();
      file().tests.splice(file().tests.indexOf(t), 1);
      results.delete(t.id);
      [open, editing] = [undefined, false];
      hideResult();
      save();
    });

  // what has a default. Folded, it still says what was changed
  function more(t, r, own) {
    const set = inEffect(t, r),
      others = ctx
        .pieces()
        .map(p => [p.name, words(p.name)])
        .filter(([n]) => n !== t.part);
    if (t.clear && !others.some(([n]) => n === t.clear))
      others.unshift([t.clear, `${words(t.clear)} (not in the model)`]);
    const name = element('input', {
      type: 'text',
      value: unnamed(t) ? '' : t.name,
      placeholder: title({ ...t, name: '' }),
      ariaLabel: 'Name',
      onchange: () => {
        t.name = name.value.trim() || free();
        save();
      },
    });
    const setRadius = (p, v) => {
      p.at.radius = v;
      if (p.opposite) p.opposite.radius = v;
    };
    const which = i => (t.presses.length > 1 ? ` ${i + 1}` : '');
    const fold = element(
      'details',
      { className: 'more', open: options },
      element('summary', {}, 'Options', element('small', { textContent: set.join(', ') })),
      line('Name', name),
      line('Made of', materialChoice(t.part)),
      ...(own ? figures(t.part, own) : []),
      ...t.presses.flatMap((p, i) => [
        p.at.radius &&
          line(
            `Spot width${which(i)}`,
            number(2 * p.at.radius, v => setRadius(p, v / 2)),
            element('em', { textContent: 'mm' }),
          ),
        !p.opposite &&
          line(
            `Pushed${which(i)}`,
            choice(
              directions,
              p.direction?.join(',') ?? '',
              v => {
                if (v) p.direction = v.split(',').map(Number);
                else delete p.direction;
              },
              'Direction',
            ),
          ),
      ]),
      element('h3', { textContent: 'Also' }),
      element(
        'div',
        { className: 'buttons' },
        button('+ Pinch', () => press('pinch')),
        button('+ Spot', () => press('spot')),
        button('+ Face', () => press('face')),
        button('+ Held face', hold),
      ),
      element('h3', { textContent: 'Held up by' }),
      ...supporters(t, r),
      element('h3', { textContent: 'Passes when' }),
      line(
        'Moves at most',
        number(
          t.limit,
          v => {
            if (v === undefined) delete t.limit;
            else t.limit = v;
          },
          { optional: true, placeholder: 'any' },
        ),
        element('em', { textContent: 'mm' }),
      ),
      line(
        "Doesn't reach",
        choice(
          [['', 'no rule'], ...others],
          t.clear ?? '',
          v => {
            if (v) t.clear = v;
            else delete t.clear;
          },
          'Part it must not reach',
        ),
      ),
      element(
        'div',
        { className: 'buttons' },
        button('Duplicate', () => {
          const copy = {
            ...structuredClone(t),
            id: `test-${Date.now().toString(36)}`,
            name: unnamed(t) ? free() : `${t.name} copy`,
          };
          file().tests.splice(file().tests.indexOf(t) + 1, 0, copy);
          open = copy.id;
          hideResult();
          save();
        }),
        discard(t, 'Delete'),
      ),
    );
    fold.addEventListener('toggle', () => {
      if (fold.isConnected) options = fold.open;
    });
    return fold;
  }

  // the first "Test 3" that isn't taken
  function free() {
    let n = file().tests.length + 1;
    while (file().tests.some(t => t.name === `Test ${n}`)) n++;
    return `Test ${n}`;
  }

  let drawnFor; // what the list was drawn for
  function draw() {
    if (!page) return;
    const tests = file().tests;
    count.textContent = tests.length ? `Tests ${tests.length}` : 'Tests';
    const typing =
      body.contains(document.activeElement) && document.activeElement.matches('input:not([type=checkbox])');
    const shown = editing && open;
    if (typing && !pick && drawnFor === shown) {
      drawList();
      return drawMarks();
    } // the field being typed in stays
    drawnFor = shown;
    const t = editing && test();
    body.replaceChildren(
      ...[
        page.error && element('p', { className: 'bad', textContent: page.error }),
        problem && element('p', { className: 'bad', textContent: problem }),
        (wanted || installing) && !ready() && installBox(),
        element('ul'), // the tests down to the open one, its settings, and the others
        t && editor(t),
        t && element('ul'),
        !tests.length &&
          element('p', {
            textContent:
              'See how far a part bends when something presses or pinches it. Saved in simulation.json, so you can run it again after changing a size.',
          }),
        !(t && !t.presses.length) &&
          element(
            'div',
            { className: 'buttons' },
            button('New test', () => add(), { disabled: !!page.error }),
            tests.length > 1 &&
              button('Run all', () => run(tests.filter(t => !lacks(t)).map(t => t.id)), { className: 'all' }),
          ),
      ].filter(Boolean),
    );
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
      stop();
    });
    const li = element('li', { title: 'Click to see or change it', tabIndex: 0 }, element('b'), go, element('small'));
    li.onclick = () => {
      problem = '';
      hideResult();
      cancel();
      // a click unfolds the settings, another folds them; the result stays with the test
      [open, editing, options] = [id, open !== id || !editing, false];
      document.activeElement?.blur?.();
      showResult(id);
      draw();
    };
    li.onkeydown = e => {
      if (e.target === li && (e.key === 'Enter' || e.key === ' ')) {
        e.preventDefault();
        li.click();
        li.focus();
      }
    };
    rows.set(id, li);
    return li;
  }

  // the tests and how they came out; apart from the fields, so that it can change while one is typed in
  function drawList() {
    const [list, after] = body.querySelectorAll('ul');
    if (!list) return;
    const tests = file().tests,
      split = after ? tests.findIndex(t => t.id === open) + 1 : tests.length; // the open one's settings are right under it
    const items = tests.map(t => {
      const entry = results.get(t.id),
        busy = running?.id === t.id,
        waiting = queue.includes(t.id);
      const [kind, text] = entry ? verdict(t, entry.result) : ['plain', lacks(t) || 'Not run yet'];
      const stale = entry && old(t, entry);
      const li = rowFor(t.id),
        [name, go, small] = li.children;
      li.className = `${busy ? 'busy' : stale ? 'stale' : kind}${t.id === open ? ' picked' : ''}`;
      li.setAttribute('aria-expanded', t.id === open && editing);
      name.textContent = name.title = title(t);
      go.hidden = !busy && !!lacks(t);
      go.textContent = busy ? (running.answers ? 'Stop here' : 'Stop') : 'Run';
      go.classList.toggle('primary', !busy);
      go.disabled = !busy && (!!lacks(t) || !exact || !!running || !!installing);
      go.title = lacks(t) || (!exact ? 'Ready when the exact model is built' : '');
      small.textContent = busy
        ? `${running.step}…`
        : waiting
          ? 'Waiting'
          : t.id === open && editing && lacks(t)
            ? ''
            : stale
              ? `${text}. Changed since, run it again`
              : text;
      return li;
    });
    list.replaceChildren(...items.slice(0, split));
    after?.replaceChildren(...items.slice(split));
    const all = body.querySelector('.all');
    if (all) all.disabled = tests.every(lacks) || !exact || !!running || !!installing;
  }

  // the panel shows the tests, or something else again
  function turned() {
    if (body.hidden) {
      cancel();
      hideResult();
      draw();
    }
    drawMarks();
  }

  // a new model is on screen: results stay, marked as from before it
  function model(next) {
    report = next;
    chosen.clear();
    if (!page) load();
    if (drawing) {
      ctx.arrange();
      drawCard();
    }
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
        if (now.step !== running.step) {
          running.step = now.step;
          drawList();
          if (drawing) say();
        }
        if (now.answers > (running.answers ?? 0)) {
          running.answers = now.answers;
          closer(running);
        }
      } else finished();
    }
    if (next.installing && next.installing !== installing) {
      installing = next.installing;
      draw();
    } else if (!next.installing && installing) installed();
    else if (wanted && exact && !could && ready() && !running) run(wanted);
    if (could !== exact || was !== version) {
      drawList();
      if (drawing) drawCard();
    }
  }

  // another project: nothing of this one is kept
  function reset() {
    cancel();
    hideResult();
    results.clear();
    chosen.clear();
    [open, editing, options, running, queue, problem, page] = [undefined, false, false, undefined, [], '', undefined];
    empty(marks); // the new one's tests are read when its model is shown
  }

  load();
  // a material chosen a moment ago may have been undone
  const undone = () => {
    chosen.clear();
    draw();
  };

  // parts have other names, and simulation.json with them: what isn't saved yet goes first
  const allSaved = () => saving;
  function renamed(parts) {
    for (const [name, material] of [...chosen])
      if (parts[name]) {
        chosen.delete(name);
        chosen.set(parts[name], material);
      }
    return page && load();
  }

  return {
    bent,
    shows,
    undone,
    madeOfChoice,
    allSaved,
    renamed,
    showing: () => !!drawing,
    picking: () => !!pick,
    click,
    cancel,
    add,
    model,
    state,
    reset,
    turned,
  };
}
