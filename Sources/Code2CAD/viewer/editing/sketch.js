// A sketch drawn on a flat face, then extruded: a click takes the face, the camera turns to it, and lines, arcs, rectangles and
// circles are drawn there with their dimensions. Extrude shows it standing on the face or cut into it, pulled by an arrow, and
// Apply writes `.extrude(on: .top, h: bossHeight) { Circle(d: 12) }` in the code of the part (Code2CADCore's SketchEdit)
import * as THREE from 'three';
import { highlight } from '../view/edges.js';
import { along, sides } from './hole.js';
import * as strokes from './sketch-shapes.js';
import { far, tidy } from './sketch-shapes.js';

const keys = { l: 'line', a: 'arc', r: 'rectangle', c: 'circle', v: 'select' };
const orange = 0xf97316,
  blue = 0x2563eb;
const round = (value, step) => Math.round(value / step) * step;
const read = text => (/^\s*-?(\d+[.,]?\d*|[.,]\d+)\s*$/.test(text) ? Number(text.replace(',', '.')) : NaN);

// ctx: { knows(), camera, controls, renderer, redraw, pieces(), owner(part), twins(part), hit(e), keepsEnter(e), face(piece, face), axes(piece, look),
//        entered(), look(owner) gives what matters of the code or a text, turnTo(direction, box), apply(owner, drawing) gives what is wrong or nothing }
export function drawing(ctx) {
  const canvas = ctx.renderer.domElement,
    button = document.querySelector('[data-draw]'),
    bar = document.getElementById('drawing'),
    say = bar.querySelector('p');
  const field = Object.fromEntries([...bar.querySelectorAll('[name]')].map(f => [f.name, f]));
  const tools = [...bar.querySelectorAll('[data-pen]')],
    ways = [...bar.querySelectorAll('[data-way]')],
    submit = bar.querySelector('[type=submit]');
  const labels = canvas.parentElement.appendChild(
    Object.assign(document.createElement('div'), { id: 'drawing-labels' }),
  );
  let on = false,
    busy = false,
    turn = 0;
  let spot; // the face: { part, look, places: { add, cut }, u, v, n, o, triangles, snaps, deep }, o its x = y = 0, on the part as its mesh has it
  let stage = 'draw',
    tool = 'rectangle',
    way = 'add';
  let shapes = [],
    past = [],
    selected; // the number of one
  let draft; // the shape under the pointer: { kind, from }, or { kind: 'outline', points, bulges, chord }, chord the end of an arc that isn't bent yet
  let locks = {}; // what was typed of it
  let cursor,
    guides = [];
  /** @type {any} */
  let drag;

  const idle = 'Click the flat face to draw on';
  const words = name => name.replaceAll('_', ' ');
  function tell(text, bad = false) {
    say.textContent = text;
    say.classList.toggle('bad', bad);
  }
  const pieceOf = name => ctx.pieces().find(p => p.name === name);

  // ---- the face

  const corner = (piece, i) =>
    new THREE.Vector3().fromBufferAttribute(piece.solid.geometry.getAttribute('position'), i);
  // out of a triangle, as long as twice its area
  const facing = (piece, f) => {
    const [a, b, c] = [0, 1, 2].map(i => corner(piece, 3 * f + i));
    return b.sub(a).cross(c.sub(a));
  };
  // which way a face looks, nothing when it is round
  function flat(piece, triangles) {
    const all = triangles.map(f => facing(piece, f)),
      out = all
        .reduce((a, b) => (b.lengthSq() > a.lengthSq() ? b : a))
        .clone()
        .normalize();
    return out.lengthSq() && all.every(n => n.length() < 1e-6 || n.normalize().dot(out) > 0.9999) ? out : undefined;
  }
  function extent(piece, triangles, way) {
    let low = Infinity,
      high = -Infinity;
    for (const f of triangles)
      for (let i = 3 * f; i < 3 * f + 3; i++) {
        const d = corner(piece, i).dot(way);
        low = Math.min(low, d);
        high = Math.max(high, d);
      }
    return [low, high];
  }
  // right and up on a face, as letCAD's Plane has them
  function frame(out, axes) {
    const n = ['x', 'y', 'z'].map(a => out.dot(axes[a])),
      named = Object.entries(sides).find(([, s]) => along(axes, s[2]).dot(out) > 0.999999);
    if (named)
      return {
        side: named[0],
        u: along(axes, named[1][0]),
        v: along(axes, named[1][1]),
        n: along(axes, named[1][2]),
        facing: n,
      };
    const up = new THREE.Vector3(0, 0, 1).addScaledVector(new THREE.Vector3(...n), -n[2]).normalize(),
      right = up.clone().cross(new THREE.Vector3(...n));
    const onModel = d => ['x', 'y', 'z'].reduce((sum, a) => sum.addScaledVector(axes[a], d[a]), new THREE.Vector3());
    return { u: onModel(right), v: onModel(up), n: out.clone(), facing: n };
  }

  const known = new WeakMap(); // every flat face of a piece: { triangles, side, facing, center }
  function faces(piece, axes) {
    if (known.has(piece)) return known.get(piece);
    const done = new Set(),
      found = [],
      count = piece.solid.geometry.getAttribute('position').count / 3;
    for (let f = 0; f < count; f++) {
      if (done.has(f)) continue;
      const triangles = ctx.face(piece, f);
      triangles.forEach(t => done.add(t));
      const out = flat(piece, triangles);
      if (!out) continue;
      const { side, u, v, n, facing } = frame(out, axes);
      const center = [u, v, n].reduce((sum, d) => {
        const [low, high] = extent(piece, triangles, d);
        return sum.addScaledVector(d, (low + high) / 2);
      }, new THREE.Vector3());
      found.push({ triangles, side, facing, center });
    }
    known.set(piece, found);
    return found;
  }
  // what names that face and no other: the way it looks, and of several the one furthest to a side
  function rule(piece, axes, triangles) {
    const all = faces(piece, axes),
      mine = all.find(f => f.triangles === triangles);
    if (!mine) return;
    const isSloped = f => Math.abs(f.facing[2]) > 1e-4 && Math.abs(f.facing[2]) < 1 - 1e-4;
    if (isSloped(mine) && all.filter(isSloped).length === 1) return {};
    const most = Math.max(...mine.facing.map(Math.abs)),
      looks = mine.side ? { looks: mine.side } : { facing: mine.facing.map(d => (Math.abs(d) < 1e-5 ? 0 : d / most)) };
    const same = all.filter(f => f.facing.reduce((sum, d, i) => sum + d * mine.facing[i], 0) > 0.99999);
    const furthest = (some, side) => {
      const d = along(axes, sides[side][2]),
        at = mine.center.dot(d);
      return some.every(f => f.center.dot(d) < at + 1e-3) ? some.filter(f => f.center.dot(d) > at - 0.05) : some;
    };
    if (same.length === 1) return looks;
    const names = Object.keys(sides);
    for (const a of names) if (furthest(same, a).length === 1) return { ...looks, at: [a] };
    for (const a of names)
      for (const b of names) if (furthest(furthest(same, a), b).length === 1) return { ...looks, at: [a, b] };
  }

  async function place({ piece, hit }, again = false) {
    const owner = ctx.owner(piece.name),
      mine = ++turn,
      stop = text => (again ? drop(text) : tell(text, true));
    if (!owner) return stop(`${words(piece.name)} isn't made by a struct of its own, draw it in the code`);
    if (!again) tell('Finding the face…');
    const look = await ctx.look(owner);
    if (mine !== turn) return;
    const axes = typeof look === 'string' ? look : await ctx.axes(piece, look);
    if (mine !== turn) return;
    if (typeof axes === 'string') return stop(axes.replace('cut it', 'draw it'));
    const triangles = ctx.face(piece, hit.faceIndex),
      out = flat(piece, triangles);
    if (!out) return stop('That face is round, choose a flat one');
    const { side, u, v, n } = frame(out, axes),
      every = Array.from({ length: piece.solid.geometry.getAttribute('position').count / 3 }, (_, f) => f);
    const [low, high] = extent(piece, every, n),
      level = corner(piece, 3 * triangles[0]).dot(n),
      start = high - level;
    let places,
      around = triangles;
    if (side && start < 0.05) {
      places = { add: { side }, cut: { side } };
      around = every;
    } else {
      const named = rule(piece, axes, triangles);
      places = { add: named, cut: named ?? (side && { side, start: tidy(start) }) };
      if (!places.cut) return stop("Studio can't tell that face from the others like it in the code, draw it there");
      if (!named) around = every;
    }
    const middle = [u, v].map(d => {
      const [l, h] = extent(piece, around, d);
      return (l + h) / 2;
    });
    const o = u.clone().multiplyScalar(middle[0]).addScaledVector(v, middle[1]).addScaledVector(n, level);
    if (again && Math.abs(o.clone().sub(spot.o).dot(n)) > 1e-3 && !shapes.length) again = false;
    const [across, up] = [u, v].map((d, i) => extent(piece, triangles, d).map(x => x - middle[i]));
    spot = {
      part: piece.name,
      look,
      places,
      u,
      v,
      n,
      o,
      triangles,
      across,
      up,
      deep: level - low,
      hit: piece.solid.worldToLocal(hit.point.clone()),
    };
    spot.snaps = corners(piece);
    if (!places.add) way = 'cut';
    board();
    draw();
    if (again) return;
    face();
    choose('rectangle');
    const twins = ctx.twins(piece.name);
    if (twins > 1) tell(`${say.textContent}. All ${twins} parts made by ${owner} get it`);
  }
  // the ends and middles of the part's straight edges on the face
  function corners(piece) {
    const found = new Map(),
      add = p => {
        const [x, y] = flatten(p);
        found.set(`${x.toFixed(2)} ${y.toFixed(2)}`, [tidy(x), tidy(y)]);
      };
    for (const l of piece.lines.sharp) {
      const ends = [0, l.length - 3].map(i => new THREE.Vector3(l[i], l[i + 1], l[i + 2]));
      if (ends.some(p => Math.abs(p.clone().sub(spot.o).dot(spot.n)) > 0.01)) continue;
      ends.forEach(add);
      if (l.length === 6) add(ends[0].clone().add(ends[1]).divideScalar(2));
      if (found.size > 400) break;
    }
    return [...found.values()];
  }
  const flatten = p => {
    const d = p.clone().sub(spot.o);
    return [d.dot(spot.u), d.dot(spot.v)];
  };
  /** @type {(at: number[], up?: number) => THREE.Vector3} */
  const solid = ([x, y], up = 0) =>
    spot.o.clone().addScaledVector(spot.u, x).addScaledVector(spot.v, y).addScaledVector(spot.n, up);

  // straight at the face, with its own up to the top, a little from below so that there is an up at all
  const lean = by => spot.n.clone().addScaledVector(spot.v, Math.abs(spot.n.z) > 0.9 ? -by * Math.sign(spot.n.z) : 0);
  // the face in the model, and as much below it as the bar covers
  function room() {
    const piece = pieceOf(spot.part),
      [[l, r], [b, t]] = [spot.across, spot.up],
      more = 0.3 * Math.max(t - b, 0.6 * (r - l), 5);
    return new THREE.Box3().setFromPoints(
      [
        [l, b - more],
        [r, b - more],
        [l, t],
        [r, t],
      ].map(p => piece.solid.localToWorld(solid(p))),
    );
  }
  const face = () => ctx.turnTo(lean(0.05), room());
  const tilt = () =>
    ctx.turnTo(
      spot.n
        .clone()
        .addScaledVector(spot.u, 0.7)
        .add(Math.abs(spot.n.z) > 0.9 ? lean(0.8).sub(spot.n) : new THREE.Vector3(0, 0, 0.6)),
      room(),
    );

  // ---- drawn on the model

  let fixed = [],
    drawn = [];
  function erase(list) {
    for (const [root, o] of list) {
      root.remove(o);
      o.dispose
        ? o.dispose()
        : o.traverse(c => {
            c.geometry?.dispose();
            c.material?.dispose();
          });
    }
    list.length = 0;
  }
  function show(list, o, order) {
    const piece = pieceOf(spot.part);
    if (!piece) return;
    if (order) o.renderOrder = order;
    piece.root.add(o);
    list.push([piece.root, o]);
  }
  const over = (color, opacity = 1) => ({ color, opacity, transparent: true, depthTest: false, depthWrite: false });
  const thin = (points, color, opacity) =>
    new THREE.LineSegments(
      new THREE.BufferGeometry().setFromPoints(points),
      new THREE.LineBasicMaterial(over(color, opacity)),
    );

  // the face, a grid on it, and the lines through its middle
  function board() {
    erase(fixed);
    const piece = pieceOf(spot.part),
      geometry = new THREE.BufferGeometry().setFromPoints(
        spot.triangles.flatMap(f => [0, 1, 2].map(i => corner(piece, 3 * f + i))),
      );
    show(
      fixed,
      new THREE.Mesh(geometry, new THREE.MeshBasicMaterial({ ...over(0xffffff, 0.45), side: THREE.DoubleSide })),
      201,
    );
    const [[l, r], [b, t]] = [spot.across, spot.up],
      step = [1, 2, 5, 10, 20, 50, 100].find(s => Math.max(r - l, t - b) / s <= 40) ?? 200,
      grid = [];
    for (let x = Math.ceil(l / step) * step; x <= r; x += step) grid.push(solid([x, b]), solid([x, t]));
    for (let y = Math.ceil(b / step) * step; y <= t; y += step) grid.push(solid([l, y]), solid([r, y]));
    show(fixed, thin(grid, 0x71717a, 0.18), 201.1);
    show(
      fixed,
      thin(
        [
          solid([Math.min(l, 0), 0]),
          solid([Math.max(r, 0), 0]),
          solid([0, Math.min(b, 0)]),
          solid([0, Math.max(t, 0)]),
        ],
        orange,
        0.55,
      ),
      201.2,
    );
  }

  const line = (points, up = 0) => points.flatMap(p => solid(p, up).toArray());
  const closed = points => [...points, points[0]];
  function draw() {
    erase(drawn);
    if (!spot || !pieceOf(spot.part)) return ctx.redraw();
    stage === 'raise' ? drawRaised() : drawFlat();
    label();
    ctx.redraw();
  }
  function drawFlat() {
    shapes.forEach((s, i) =>
      show(
        drawn,
        highlight(
          [line(closed(strokes.outline(s)))],
          { color: i === selected ? orange : blue, width: i === selected ? 3 : 2.5 },
          203,
          true,
        ),
      ),
    );
    const dots = [],
      open = draft && drafted();
    if (open?.points.length > 1) show(drawn, highlight([line(open.points)], { color: orange, width: 3 }, 204, true));
    if (draft?.kind === 'outline') dots.push(...draft.points, ...(draft.chord ? [draft.chord] : []));
    if (selected !== undefined && !draft) dots.push(...strokes.handles(shapes[selected]));
    if (cursor && tool !== 'select') dots.push(cursor.at);
    if (dots.length)
      show(
        drawn,
        new THREE.Points(
          new THREE.BufferGeometry().setFromPoints(dots.map(p => solid(p))),
          new THREE.PointsMaterial({ ...over(orange), size: 8 * ctx.renderer.getPixelRatio(), sizeAttenuation: false }),
        ),
        205,
      );
    if (guides.length)
      show(
        drawn,
        thin(
          guides.flat().map(p => solid(p)),
          orange,
          0.7,
        ),
        202,
      );
  }

  // ---- the shape under the pointer

  // its points so far, and as a shape when it is whole
  function drafted() {
    const to = cursor?.at ?? draft.from ?? draft.points.at(-1);
    if (draft.kind === 'rectangle') {
      const shape = strokes.rectangle(draft.from, sized(to));
      return { shape, points: closed(strokes.outline(shape)) };
    }
    if (draft.kind === 'circle') {
      const shape = {
        kind: 'circle',
        x: draft.from[0],
        y: draft.from[1],
        width: tidy(locks.width ?? 2 * far(draft.from, to)),
      };
      return { shape, points: shape.width ? closed(strokes.outline(shape)) : [] };
    }
    const { points, bulges, chord } = draft,
      last = points.at(-1),
      end = chord ?? sized(to),
      bulge = chord ? bend() : 0;
    const all = points.slice(0, -1).flatMap((p, i) => strokes.along(p, points[i + 1], bulges[i]));
    return { end, bulge, points: [...all, ...strokes.along(last, end, bulge), end] };
  }
  // where the pointer is, but as far away as was typed
  function sized(to) {
    if (draft.kind === 'rectangle') {
      const [x, y] = draft.from;
      return [
        x + (locks.width ? (to[0] < x ? -1 : 1) * locks.width : to[0] - x),
        y + (locks.height ? (to[1] < y ? -1 : 1) * locks.height : to[1] - y),
      ];
    }
    if (locks.length === undefined && locks.angle === undefined) return to;
    const from = draft.points.at(-1),
      angle = locks.angle !== undefined ? (locks.angle * Math.PI) / 180 : Math.atan2(to[1] - from[1], to[0] - from[0]),
      length = locks.length ?? far(from, to);
    return [tidy(from[0] + length * Math.cos(angle)), tidy(from[1] + length * Math.sin(angle))];
  }
  // of the arc to `chord` through the pointer: going on smoothly from the side before it, or into the first one, half a circle, or a round radius
  function bend() {
    const { points, bulges, chord } = draft,
      from = points.at(-1),
      n = points.length,
      raw = strokes.bulgeThrough(from, cursor.raw, chord);
    if (!raw) return 0;
    if (locks.radius) return strokes.bulgeFor(from, chord, locks.radius, raw);
    const stops = [1, -1],
      isLast = far(chord, points[0]) < 1e-6;
    if (n > 1) stops.push(strokes.bulgeAlong(from, strokes.heading(points[n - 2], from, bulges[n - 2]), chord));
    if (isLast && n > 1)
      stops.push(
        -strokes.bulgeAlong(
          chord,
          strokes.heading(points[0], points[1], bulges[0], true).map(d => -d),
          from,
        ),
      );
    const at = b => strokes.through(from, chord, b),
      stop = stops.filter(Boolean).sort((a, b) => far(at(a), at(raw)) - far(at(b), at(raw)))[0];
    if (stop && far(at(stop), at(raw)) < cursor.near) return stop;
    const r = round(strokes.radius(from, chord, raw), cursor.step);
    return r > far(from, chord) / 2 ? strokes.bulgeFor(from, chord, r, raw) : raw;
  }
  const canClose = () =>
    draft?.kind === 'outline' &&
    (draft.points.length > 2 || draft.bulges.some(Boolean) || (draft.points.length === 2 && tool === 'arc'));

  // the pointer on the face: on a corner or a middle, in line with one, or at a round number
  function snap(raw, near, free, skip) {
    const step = free ? 0.1 : ([0.1, 0.5, 1, 5, 10].find(s => s >= near * 0.35) ?? 50),
      own = draft?.points ?? (draft ? [draft.from] : []);
    guides = [];
    if (free) return { raw, near, step, at: raw.map(d => tidy(round(d, step))) };
    if (canClose() && far(raw, own[0]) < near * 1.3) return { raw, near, step, at: own[0], closes: true };
    const others = [
      [0, 0],
      ...own,
      ...spot.snaps,
      ...shapes.flatMap((s, i) => (i === skip ? [] : [strokes.place(s), ...strokes.handles(s)])),
    ];
    const on = others.filter(p => far(p, raw) < near).sort((a, b) => far(a, raw) - far(b, raw))[0];
    if (on) return { raw, near, step, at: on };
    const refs = [];
    const at = [0, 1].map(k => {
      const ref = others
        .filter(p => Math.abs(p[k] - raw[k]) < near * 0.6)
        .sort((a, b) => Math.abs(a[k] - raw[k]) - Math.abs(b[k] - raw[k]) || far(a, raw) - far(b, raw))[0];
      if (ref) refs.push(ref);
      return ref ? ref[k] : tidy(round(raw[k], step));
    });
    guides = refs.map(ref => [ref, at]);
    return { raw, near, step, at };
  }

  // a click there with a pen
  function put() {
    if (!draft) {
      selected = undefined;
      draft = ['line', 'arc'].includes(tool)
        ? { kind: 'outline', points: [cursor.at], bulges: [] }
        : { kind: tool, from: cursor.at };
      return hint();
    }
    const now = drafted();
    if (now.shape) {
      if (!strokes.problem(now.shape)) keep(now.shape);
      return;
    }
    const from = draft.points.at(-1),
      closes = far(now.end, draft.points[0]) < 1e-6;
    if (far(from, now.end) < 1e-3 || (closes && !canClose())) return;
    if (tool === 'arc' && !draft.chord) {
      draft.chord = now.end;
      locks = {};
      return hint();
    }
    if (closes) return close(now.bulge);
    draft.points.push(now.end);
    draft.bulges.push(now.bulge);
    draft.chord = undefined;
    locks = {};
    hint();
  }
  // back to where the path starts
  function close(bulge = 0) {
    const shape = { kind: 'outline', points: draft.points, bulges: [...draft.bulges, bulge] },
      wrong = strokes.problem(shape);
    if (wrong) {
      draft.chord = undefined;
      return tell(wrong, true);
    }
    keep(shape);
  }
  function remember() {
    past.push(JSON.stringify(shapes));
  }
  function keep(shape) {
    remember();
    shapes.push(shape);
    selected = shapes.length - 1;
    draft = undefined;
    locks = {};
    hint();
  }
  function remove() {
    if (selected === undefined) return;
    remember();
    shapes.splice(selected, 1);
    selected = undefined;
    hint();
    draw();
  }
  // the last point of a path, or the last change
  function undo() {
    if (draft?.chord) draft.chord = undefined;
    else if (draft?.points?.length > 1) {
      draft.points.pop();
      draft.bulges.pop();
    } else if (draft) draft = undefined;
    else if (past.length) {
      shapes = JSON.parse(past.pop());
      selected = undefined;
    }
    locks = {};
    hint();
    draw();
  }

  function hint() {
    const how = {
      line: draft
        ? 'Click the next point, or type the length. Back at the start it closes'
        : 'Click where the outline starts',
      arc: draft?.chord
        ? 'Move to bend it, or type the radius'
        : draft
          ? 'Click where the arc ends'
          : 'Click where the outline starts',
      rectangle: draft
        ? 'Click the opposite corner, or type the width, Tab, the height'
        : 'Click a corner, or drag from one to the other',
      circle: draft ? 'Click how far it goes, or type the diameter' : 'Click its middle, or drag out from there',
      select:
        selected === undefined
          ? 'Click a shape to change it, or drag beside them to turn the model'
          : 'Drag it or its corners, or type a size',
    }[tool];
    tell(how);
    arrange();
  }

  // ---- its dimensions, as fields over the model

  function shown() {
    if (!spot || stage !== 'draw') return [];
    if (!draft) return selected === undefined ? [] : strokes.dimensions(shapes[selected]);
    if (!cursor) return [];
    const now = drafted();
    if (now.shape) return strokes.dimensions(now.shape);
    const from = draft.points.at(-1),
      middle = [(from[0] + now.end[0]) / 2, (from[1] + now.end[1]) / 2],
      length = far(from, now.end);
    if (draft.chord)
      return now.bulge
        ? [
            {
              key: 'radius',
              name: 'Radius',
              sign: 'R',
              value: strokes.radius(from, now.end, now.bulge),
              at: strokes.through(from, now.end, now.bulge),
              away: middle,
            },
          ]
        : [];
    if (length < 1e-6 && locks.length === undefined) return [];
    return [
      {
        key: 'length',
        name: 'Length',
        value: length,
        at: middle,
        away: [middle[0] - now.end[1] + from[1], middle[1] + now.end[0] - from[0]],
      },
      {
        key: 'angle',
        name: 'Angle',
        unit: '°',
        value: tidy((Math.atan2(now.end[1] - from[1], now.end[0] - from[0]) * 180) / Math.PI),
        at: from,
        away: now.end,
      },
    ];
  }
  let dims = [];
  function label() {
    dims = shown();
    const kept = new Map([...labels.children].map(l => [l.dataset.key, l]));
    const want = dims.map(d => {
      const key = `${draft ? 'draft' : selected} ${d.key}`;
      let l = kept.get(key);
      if (!l) {
        l = Object.assign(document.createElement('label'), { title: d.name });
        l.dataset.key = key;
        const input = Object.assign(document.createElement('input'), {
          type: 'text',
          inputMode: 'decimal',
          autocomplete: 'off',
          spellcheck: false,
        });
        input.setAttribute('aria-label', `${d.name} in ${d.unit ? 'degrees' : 'mm'}`);
        l.append(...(d.sign ? [d.sign] : []), input, ...(d.unit ? [d.unit] : []));
        input.oninput = () => typed(input, l);
        input.onchange = () => {
          if (!draft) resize(l, input);
        };
        input.onfocus = () => input.select();
      }
      const input = l.querySelector('input');
      if (document.activeElement !== input) input.value = tidy(d.value);
      input.style.width = `${Math.max(2, input.value.length) + 0.5}ch`;
      l.classList.toggle('typed', !!draft && d.key in locks);
      l.classList.toggle('drafted', !!draft); // the pointer goes through it
      kept.delete(key);
      return l;
    });
    for (const l of kept.values()) l.remove();
    want.forEach((l, i) => {
      if (labels.children[i] !== l) labels.insertBefore(l, labels.children[i] ?? null);
    });
    placeLabels();
  }
  const keyOf = l => l.dataset.key.split(' ')[1];
  function typed(input, l) {
    input.style.width = `${Math.max(2, input.value.length) + 0.5}ch`;
    if (!draft) return;
    const value = read(input.value),
      key = keyOf(l);
    if (key === 'angle' ? Number.isFinite(value) : value > 0) locks[key] = value;
    else delete locks[key];
    draw();
  }
  function resize(l, input) {
    const key = keyOf(l),
      value = read(input.value),
      shape = shapes[selected],
      old = dims.find(d => String(d.key) === key)?.value;
    if (!shape || Math.abs(value - old) < 5e-4) return;
    const next =
        value > 0 && value < 10_000
          ? strokes.resized(shape, shape.kind === 'outline' ? Number(key) : key, value)
          : undefined,
      wrong = next ? strokes.problem(next) : 'Give a size above 0 mm';
    if (wrong) {
      input.value = tidy(old);
      return tell(wrong, true);
    }
    remember();
    shapes[selected] = next;
    hint();
    draw();
  }
  function screen(point) {
    const p = pieceOf(spot.part).solid.localToWorld(point.clone()).project(ctx.camera);
    return [((p.x + 1) / 2) * canvas.clientWidth, ((1 - p.y) / 2) * canvas.clientHeight];
  }
  function placeLabels() {
    if (!labels.children.length || !spot || !pieceOf(spot.part)) return;
    ctx.camera.updateMatrixWorld();
    // beside what they measure, so that it can still be clicked
    [...labels.children].forEach((l, i) => {
      if (!dims[i]) return;
      const at = screen(solid(dims[i].at)),
        away = screen(solid(dims[i].away)),
        d = far(at, away) || 1,
        out = [0, 1].map(k => (at[k] - away[k]) / d);
      const [x, y] = [at[0] + out[0] * (12 + l.offsetWidth / 2), at[1] + out[1] * 21];
      l.style.transform = `translate(${x}px, ${y}px) translate(-50%, -50%)`;
    });
  }

  // ---- extruded

  const height = () => Number(field.size.value);
  const isThrough = () => way === 'cut' && field.through.checked;
  let arrow; // from where to where the one to pull goes, and its middle on the face
  function drawRaised() {
    const long = isThrough() ? spot.deep : height();
    if (!(long > 0)) {
      arrow = undefined;
      return;
    }
    const to = way === 'add' ? long : -long,
      made = strokes.nested(shapes),
      color = way === 'add' ? orange : 0x18181b;
    const onFace = new THREE.Matrix4().makeBasis(spot.u, spot.v, spot.n).setPosition(spot.o),
      path = (s, Kind) => new Kind(strokes.outline(s).map(p => new THREE.Vector2(...p)));
    for (const { shape, holes } of made) {
      const flat = path(shape, THREE.Shape);
      flat.holes = holes.map(h => path(h, THREE.Path));
      const mesh = new THREE.Mesh(
        new THREE.ExtrudeGeometry(flat, { depth: long, bevelEnabled: false }).translate(0, 0, Math.min(to, 0)),
        new THREE.MeshBasicMaterial({ ...over(color, way === 'add' ? 0.3 : 0.4), side: THREE.DoubleSide }),
      );
      mesh.applyMatrix4(onFace);
      show(drawn, mesh, 202);
      const rims = [shape, ...holes].map(s => closed(strokes.outline(s)));
      show(
        drawn,
        highlight(
          rims.flatMap(r => [line(r), line(r, to)]),
          { color: orange, width: 2 },
          203,
          true,
        ),
      );
    }
    const first = made[0].shape,
      foot =
        first.kind === 'outline'
          ? [0, 1].map(k => strokes.outline(first).reduce((sum, p, _, all) => sum + p[k] / all.length, 0))
          : [first.x, first.y];
    arrow = { foot, to };
    const head = new THREE.Group(),
      material = new THREE.MeshBasicMaterial(over(orange)),
      up = Math.sign(to);
    head.add(
      new THREE.Mesh(new THREE.CylinderGeometry(1.5, 1.5, 24).translate(0, 12, 0), material),
      new THREE.Mesh(new THREE.ConeGeometry(6, 14, 24).translate(0, 31, 0), material),
    );
    head.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), spot.n.clone().multiplyScalar(up));
    head.position.copy(solid(foot, to));
    head.children.forEach(c => {
      c.renderOrder = 206;
    });
    arrow.head = head;
    scaleArrow();
    show(drawn, head);
  }
  // mm for a pixel there
  const pixel = at =>
    (2 * ctx.camera.position.distanceTo(at) * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2))) /
    (canvas.clientHeight || 1);
  function scaleArrow() {
    arrow?.head?.scale.setScalar(pixel(arrow.head.position));
  }
  function onArrow(e) {
    if (stage !== 'raise' || !arrow) return;
    const at = arrow.head.position,
      r = canvas.getBoundingClientRect(),
      p = [e.clientX - r.left, e.clientY - r.top];
    const [a, b] = [at, at.clone().addScaledVector(spot.n, Math.sign(arrow.to) * 38 * pixel(at))].map(screen);
    return strokes.distance(p, [a, b]) < 11;
  }
  // how far out of the face the pointer is, along the arrow
  function pulled(e) {
    const { ray } = rayAt(e),
      from = pieceOf(spot.part).solid.localToWorld(solid(arrow.foot)),
      between = from.clone().sub(ray.origin),
      b = spot.n.dot(ray.direction),
      rest = 1 - b * b;
    return rest < 1e-3 ? undefined : (b * between.dot(ray.direction) - between.dot(spot.n)) / rest;
  }
  function pull(e) {
    const at = pulled(e);
    if (at === undefined) return;
    const step = [0.1, 0.5, 1, 5].find(s => s >= 2 * pixel(arrow.head.position)) ?? 10;
    let to = tidy(round(at - drag.off, step));
    if (!spot.places.add && to > 0) to = -step;
    if (!to) return;
    way = to > 0 ? 'add' : 'cut';
    field.through.checked = false;
    field.size.value = Math.abs(to);
    arrange();
    draw();
  }

  function arrange() {
    bar.dataset.stage = !spot ? 'face' : stage;
    for (const b of tools) b.setAttribute('aria-checked', b.dataset.pen === tool);
    for (const b of ways) {
      b.setAttribute('aria-checked', b.dataset.way === way);
      b.disabled = !spot?.places[b.dataset.way];
    }
    const shape = !draft && shapes[selected];
    bar.querySelector('[data-at]').hidden = !shape;
    if (shape)
      [field.x, field.y].forEach((f, k) => {
        if (document.activeElement !== f) f.value = tidy(strokes.place(shape)[k]);
      });
    submit.textContent = stage === 'draw' ? 'Extrude…' : way === 'add' ? 'Add' : 'Cut';
    submit.disabled = busy || (stage === 'draw' && !shapes.length && !canClose());
    field.through.closest('label').hidden = way !== 'cut';
    field.size.closest('label').hidden = isThrough();
    if (on) canvas.style.cursor = !spot || (stage === 'draw' && tool !== 'select') ? 'crosshair' : '';
  }
  function choose(name) {
    if (tool !== name && !(draft?.kind === 'outline' && ['line', 'arc'].includes(name))) draft = undefined;
    if (draft) draft.chord = undefined;
    tool = name;
    locks = {};
    guides = [];
    if (tool !== 'select') selected = undefined;
    hint();
    draw();
  }
  function step(to) {
    stage = to;
    draft = undefined;
    guides = [];
    cursor = undefined;
    if (stage === 'draw') {
      hint();
      face();
      return draw();
    }
    tell('Pull the arrow, or type how far. Into the part it cuts');
    arrange();
    draw();
    tilt();
    field.size.focus();
    field.size.select();
  }

  // ---- the pointer

  function rayAt(e) {
    const r = canvas.getBoundingClientRect(),
      ray = new THREE.Raycaster();
    ray.setFromCamera(
      new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2),
      ctx.camera,
    );
    return ray;
  }
  function under(e) {
    const piece = spot && pieceOf(spot.part);
    if (!piece) return;
    const { ray } = rayAt(e),
      at = ray.intersectPlane(
        new THREE.Plane().setFromNormalAndCoplanarPoint(spot.n, piece.solid.localToWorld(spot.o.clone())),
        new THREE.Vector3(),
      );
    return at && Math.abs(ray.direction.dot(spot.n)) > 0.02
      ? { at: flatten(piece.solid.worldToLocal(at.clone())), near: 9 * pixel(at) }
      : undefined;
  }
  // what of the sketch is there: a corner of the selected shape, or a shape by its line, or by what is in it
  /** @returns {{ shape: number, handle?: number } | undefined} */
  function touched({ at, near }) {
    const handle = selected === undefined ? -1 : strokes.handles(shapes[selected]).findIndex(p => far(p, at) < near);
    if (handle >= 0) return { shape: selected, handle };
    const all = shapes.map((s, i) => ({ shape: i, size: strokes.size(s), points: strokes.outline(s) }));
    return (
      all.find(s => strokes.distance(at, s.points) < near) ??
      all.filter(s => strokes.inside(at, s.points)).sort((a, b) => a.size - b.size)[0]
    );
  }
  function take(e) {
    canvas.setPointerCapture(e.pointerId);
    e.stopImmediatePropagation();
    document.activeElement?.blur?.();
  }

  // before the camera's controls, which would turn the model
  canvas.addEventListener(
    'pointerdown',
    e => {
      if (!on || !spot || busy || e.button !== 0 || e.ctrlKey || !pieceOf(spot.part)) return;
      if (stage === 'raise') {
        if (!onArrow(e)) return;
        take(e);
        drag = { arrow: true, off: (pulled(e) ?? arrow.to) - arrow.to };
        return;
      }
      const found = under(e);
      if (!found) return;
      if (tool === 'select') {
        const hit = touched(found);
        if (!hit) return;
        take(e);
        selected = hit.shape;
        drag = { ...hit, from: found.at, was: shapes[hit.shape], all: JSON.stringify(shapes) };
        hint();
        return draw();
      }
      take(e);
      cursor = snap(found.at, found.near, e.altKey);
      drag = { pen: true, down: [e.clientX, e.clientY], began: !draft };
      if (!draft) put();
      draw();
    },
    true,
  );
  canvas.addEventListener(
    'pointermove',
    e => {
      if (!on || !spot || busy) return;
      if (stage === 'raise') {
        if (drag) {
          e.stopImmediatePropagation();
          pull(e);
        } else if (!e.buttons) canvas.style.cursor = onArrow(e) ? 'grab' : '';
        return;
      }
      if (!drag && e.buttons) return;
      const found = under(e);
      if (drag) e.stopImmediatePropagation();
      if (!found) return;
      if (tool !== 'select') {
        cursor = snap(found.at, found.near, e.altKey);
        return draw();
      }
      if (!drag) {
        const hit = touched(found);
        canvas.style.cursor = hit ? (hit.handle >= 0 ? 'crosshair' : 'move') : '';
        return;
      }
      if (drag.handle >= 0)
        shapes[drag.shape] = strokes.dragged(
          drag.was,
          drag.handle,
          snap(found.at, found.near, e.altKey, drag.shape).at,
        );
      else {
        // the shape's own place goes to a round number, or in line with something
        const was = strokes.place(drag.was),
          to = snap(
            was.map((d, k) => d + found.at[k] - drag.from[k]),
            found.near,
            e.altKey,
            drag.shape,
          ).at;
        shapes[drag.shape] = strokes.moved(drag.was, to[0] - was[0], to[1] - was[1]);
      }
      arrange();
      draw();
    },
    true,
  );
  for (const name of ['pointerup', 'pointercancel'])
    canvas.addEventListener(
      name,
      e => {
        if (!drag) return;
        e.stopImmediatePropagation();
        const { pen, down, began, was, shape, all } = drag;
        drag = undefined;
        if (pen) {
          if (name === 'pointerup' && (!began || Math.hypot(e.clientX - down[0], e.clientY - down[1]) > 5)) put();
        } else if (was) {
          guides = [];
          const wrong = strokes.problem(shapes[shape]);
          if (wrong) {
            shapes[shape] = was;
            tell(wrong, true);
          } else if (JSON.stringify(shapes) !== all) past.push(all);
          arrange();
        }
        draw();
      },
      true,
    );
  canvas.addEventListener('pointerleave', () => {
    if (on && !drag && cursor && !labels.contains(document.activeElement)) {
      if (!draft) cursor = undefined;
      guides = [];
      draw();
    }
  });
  const follow = () => {
    if (on && spot) {
      scaleArrow();
      placeLabels();
    }
  };
  ctx.controls.addEventListener('change', follow);
  new ResizeObserver(follow).observe(canvas);

  // ---- the mode

  function drop(
    text = ctx.knows()
      ? idle
      : "Restart letcad, then reload: the one running is older than this page and can't draw yet",
    bad = text !== idle,
  ) {
    turn++;
    erase(fixed);
    erase(drawn);
    labels.replaceChildren();
    [spot, drag, draft, cursor, selected, arrow] = /** @type {any[]} */ ([]);
    [stage, way, shapes, past, locks, guides, busy] = ['draw', 'add', [], [], {}, [], false];
    field.through.checked = false;
    tell(text, bad);
    arrange();
    ctx.redraw();
  }
  function start(yes) {
    if (busy) return;
    if (yes) for (const b of document.querySelectorAll('#shapes [aria-pressed=true]')) if (b !== button) b.click(); // whichever tool is on
    on = yes;
    button.setAttribute('aria-pressed', on);
    bar.hidden = !on;
    canvas.style.cursor = '';
    drop();
    if (on) ctx.entered();
  }
  button.onclick = () => start(!on);
  document.getElementById('shapes').addEventListener(
    'click',
    e => {
      const b = e.target.closest('button');
      if (on && b && b !== button) start(false);
    },
    true,
  );
  bar.querySelector('[data-cancel]').onclick = () => start(false);
  bar.querySelector('[data-back]').onclick = () => step('draw');
  bar.querySelector('[data-remove]').onclick = remove;
  for (const b of tools) b.onclick = () => choose(b.dataset.pen);
  for (const b of ways)
    b.onclick = () => {
      way = b.dataset.way;
      arrange();
      draw();
    };
  // Enter goes on with the sketch, not with the button that was clicked last
  bar.addEventListener('click', e => {
    if (e.detail) e.target.closest('button')?.blur();
  });
  field.variable.checked = localStorage.getItem('code2cad.bevel-variable') !== 'no';
  bar.addEventListener('input', e => {
    if (e.target === field.variable)
      return localStorage.setItem('code2cad.bevel-variable', field.variable.checked ? 'yes' : 'no');
    if ([field.size, field.through].includes(e.target)) {
      arrange();
      return draw();
    }
  });
  for (const [k, f] of [field.x, field.y].entries())
    f.onchange = () => {
      if (selected === undefined || f.value === '') return;
      const by = Number(f.value) - strokes.place(shapes[selected])[k];
      remember();
      shapes[selected] = strokes.moved(shapes[selected], k ? 0 : by, k ? by : 0);
      draw();
    };

  bar.onsubmit = async e => {
    e.preventDefault();
    if (busy || !spot) return;
    if (stage === 'draw') {
      if (canClose()) close();
      if (draft || !shapes.length) return draw();
      return step('raise');
    }
    if (!isThrough() && !(height() > 0)) return tell(`Give a ${way === 'add' ? 'height' : 'depth'} above 0 mm`, true);
    busy = true;
    arrange();
    const owner = ctx.owner(spot.part),
      size = isThrough() ? undefined : height();
    const problem = await ctx.apply(owner, {
      way,
      place: spot.places[way],
      size,
      hollows: spot.look.hollows,
      variable: field.variable.checked,
      shapes: strokes.nested(shapes).map(strokes.written),
    });
    busy = false;
    if (!problem) return start(false);
    tell(problem, true);
    arrange();
  };

  addEventListener(
    'keydown',
    e => {
      if (!on || busy) return;
      const inLabel = labels.contains(e.target),
        inBar = bar.contains(e.target) && e.target.matches('input:not([type=checkbox])'),
        stop = () => {
          e.preventDefault();
          e.stopImmediatePropagation();
        };
      if (
        !inLabel &&
        !inBar &&
        e.target.closest(
          '#code, #side, input:not([type=range], [type=checkbox]), textarea, select, [contenteditable], dialog, .menu',
        )
      )
        return;
      if (e.key === 'Escape') {
        stop();
        if (inLabel || inBar) e.target.blur();
        if (draft) {
          draft = undefined;
          locks = {};
          guides = [];
          hint();
          return draw();
        }
        if (stage === 'raise') return step('draw');
        if (inLabel || inBar) return;
        if (spot && tool !== 'select') return choose('select');
        if (selected !== undefined) {
          selected = undefined;
          hint();
          return draw();
        }
        return shapes.length ? tell('Cancel drops the sketch') : start(false);
      }
      if (!spot) return;
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z' && !inLabel && !inBar && stage === 'draw') {
        stop();
        return undo();
      }
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      if (inLabel) {
        e.stopImmediatePropagation();
        if (e.key === 'Tab') {
          e.preventDefault();
          const all = [...labels.querySelectorAll('input')],
            i = all.indexOf(e.target);
          all[(i + (e.shiftKey ? all.length - 1 : 1)) % all.length].focus();
        } else if (e.key === 'Enter') {
          e.preventDefault();
          e.target.blur(); // a shape's own size changes with that
          if (draft) {
            put();
            draw();
          }
        }
        return;
      }
      if (inBar) return;
      if (e.key === 'Enter') {
        if (!ctx.keepsEnter(e)) {
          stop();
          bar.requestSubmit();
        }
        return;
      }
      if (stage !== 'draw') return;
      if (e.key === 'Backspace' || e.key === 'Delete') {
        stop();
        return draft ? undo() : remove();
      }
      if (/^[\d.,]$/.test(e.key) && labels.children.length) {
        stop();
        const input = labels.querySelector('input');
        input.focus();
        input.value = e.key;
        return typed(input, input.parentElement);
      }
      if (/^[a-z]$/i.test(e.key)) {
        stop();
        if (keys[e.key.toLowerCase()]) choose(keys[e.key.toLowerCase()]);
      }
    },
    true,
  );

  return {
    on: () => on,
    click(found) {
      if (busy) return;
      if (!spot) return ctx.knows() && found ? place(found) : drop();
      if (stage === 'draw' && selected !== undefined) {
        selected = undefined;
        hint();
        draw();
      }
    },
    // another model is on screen: the sketch stays when its face is still there
    model() {
      fixed = [];
      drawn = [];
      if (!on || !spot) return;
      if (busy) return;
      const piece = pieceOf(spot.part),
        from = piece?.solid.localToWorld(spot.hit.clone().addScaledVector(spot.n, 0.5));
      const hit = piece && new THREE.Raycaster(from, spot.n.clone().negate()).intersectObject(piece.solid, false)[0];
      hit ? place({ piece, hit }, true) : drop('The model changed, click the face again');
    },
    stop: () => on && start(false),
  };
}
