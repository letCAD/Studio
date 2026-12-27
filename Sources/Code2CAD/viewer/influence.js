// The model's constants and variables on the model, `pipe = 22`, each beside the surfaces it changes, with a line to one of them.
// The server finds those one by one, building a draft with each a little larger (see /nudge), so the labels come in as they are found.

import * as THREE from 'three';

const cell = 3;  // mm: the surfaces are looked at in cubes this large
const least = 0.12;  // mm a surface goes out for one more of the size: less, and pulling it would throw the size about
const svg = tag => document.createElementNS('http://www.w3.org/2000/svg', tag);

// places on the surfaces a size changes, those that the fewest others change first: { part, at, out }, `out` away from the material.
// With `rate`, how many mm the surface goes out for one more of the size, where it can be pulled by it.
// shapes: for every size, [{ name, positions, rates }], positions as triangles, a rate for each
export function spots(shapes) {
  const cells = shapes.map(parts => {
    const all = new Map();
    for (const { name, positions: p, rates } of parts) {
      for (let i = 0; i + 8 < p.length; i += 9) {
        const [ux, uy, uz, vx, vy, vz] = [p[i + 3] - p[i], p[i + 4] - p[i + 1], p[i + 5] - p[i + 2], p[i + 6] - p[i], p[i + 7] - p[i + 1], p[i + 8] - p[i + 2]];
        const n = [uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx], area = Math.hypot(...n) / 2;
        if (!(area > 0)) continue;
        const c = [0, 1, 2].map(k => (p[i + k] + p[i + 3 + k] + p[i + 6 + k]) / 3);
        const key = [name, ...c.map(v => Math.floor(v / cell))].join();
        const here = all.get(key) ?? { part: name, area: 0, best: 0 };
        here.area += area;
        const rate = rates?.[i / 9], pulls = Math.abs(rate) >= least, good = pulls ? 1000 * area : area;  // sooner one that can be pulled
        if (good > here.best) [here.best, here.at, here.out, here.rate] = [good, c, n.map(v => v / (2 * area)), pulls ? rate : undefined];  // a real point of the surface, not a middle beside it
        all.set(key, here);
      }
    }
    return all;
  });
  const shared = new Map();
  for (const all of cells) for (const key of all.keys()) shared.set(key, (shared.get(key) ?? 0) + 1);
  return cells.map(all => {
    const list = [...all].map(([key, c]) => ({ ...c, shared: shared.get(key) }));
    if (!list.length) return [];
    const far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);
    // of those as many others change: the one nearest their middle, then each time the one farthest from those taken, to have some on every side
    const some = all => {
      const pulls = all.filter(c => c.rate), own = pulls.length ? pulls : all;
      const area = own.reduce((sum, c) => sum + c.area, 0), middle = [0, 1, 2].map(k => own.reduce((sum, c) => sum + c.at[k] * c.area, 0) / area);
      const taken = [own.reduce((best, c) => far(c.at, middle) < far(best.at, middle) ? c : best)];
      while (taken.length < Math.min(14, own.length)) {
        taken.push(own.map(c => [Math.min(...taken.map(t => far(c.at, t.at))), c]).reduce((a, b) => b[0] > a[0] ? b : a)[1]);
      }
      return taken;
    };
    const counts = [...new Set(list.map(c => c.shared))].sort((a, b) => a - b).slice(0, 4);
    return counts.flatMap(n => some(list.filter(c => c.shared === n))).map(({ part, at, out, rate }) => ({ part, at, out, rate }));
  });
}

// whether one of the triangles is at this point, and faces the same way if that is given: a round surface's are a little off it
export function covers(p, at, out) {
  const v = k => [p[k] - at[0], p[k + 1] - at[1], p[k + 2] - at[2]], dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]], less = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  for (let i = 0; i + 8 < p.length; i += 9) {
    const corners = [v(i), v(i + 3), v(i + 6)], [a, b, c] = corners, n = cross(less(b, a), less(c, a)), long = Math.hypot(...n);
    if (!(long > 0) || (out && dot(n, out) < 0.9 * long) || Math.abs(dot(a, n)) > 0.1 * long) continue;
    // within the three sides, or a tenth of a millimetre past them
    if (corners.every((q, k) => { const side = less(corners[(k + 1) % 3], q); return dot(cross(side, q.map(x => -x)), n) >= -0.1 * long * Math.hypot(...side); })) return true;
  }
  return false;
}

// how far down each label goes so that none covers another, as near to where they want to be as they can, in order
export function spread(wanted, height, top, bottom) {
  const out = [];
  wanted.forEach((y, i) => out.push(Math.max(y, top, i ? out[i - 1] + height : top)));
  for (let i = out.length - 1, most = bottom; i >= 0; i--, most -= height) out[i] = Math.min(out[i], most);
  return out.map(y => Math.max(y, top));
}

// ctx: { camera, main, canvas, model(), state(), find(key), busy(), sees(point), built(), root(part), part(), size(), point(key), open(item, box), pulls(key), pull(item), redraw() }
export function influence(ctx) {
  // one for each kind; what a requirement drives is a constant, as in the panel
  const toggles = { variables: document.querySelector('#influence-variables'), constants: document.querySelector('#influence-constants') };
  const note = document.querySelector('#influence-note');
  const titles = { variables: 'Variables on the model: each size with a slider, beside the surfaces it changes', constants: 'Constants on the model: each beside the surfaces it changes, and the requirements where they were measured' };
  const on = {};
  const any = () => on.variables || on.constants;
  const kinds = word => Object.keys(toggles).filter(k => on[k]).join(word);
  const kindOf = item => item.constant ? 'constants' : 'variables';
  const asked = item => on[kindOf(item)];
  const layer = Object.assign(document.createElement('div'), { id: 'names', hidden: true });
  const lines = svg('svg');
  lines.setAttribute('aria-hidden', true);
  layer.append(lines);
  ctx.canvas.after(layer);  // under the panels
  // part: the selected one, then only what changes it is shown, on it
  let marks = [];  // the requirements, where they were measured: { key, points, label, line, dot }, points of the scene
  let items = new Map();  // by key: { key, name, value, constant, shapes, error, spots, spot, label, line, dot }
  let part, looking = false, laid, id, seeing, looked, sights = 0, wanted;  // wanted: told as sizes are found, for a surface that was clicked

  // the sizes now, each keeping what was found for it until something newer is
  function take() {
    const now = ctx.model(), same = new Map();
    for (const m of now) same.set(m.name, (same.get(m.name) ?? 0) + 1);
    const next = new Map();
    for (const m of now) {
      const item = items.get(m.key) ?? make(m.key);
      Object.assign(item, { need: undefined, tint: undefined, constant: undefined }, m, { name: same.get(m.name) > 1 && m.group ? `${m.group}.${m.name}` : m.name });
      const text = `${item.name} = ${item.value}`;
      if (item.label.textContent !== text) {
        item.label.replaceChildren(Object.assign(document.createElement('b'), { textContent: item.name }), ` = ${item.value}`);
        item.width = undefined;
      }
      item.label.classList.toggle('constant', !!m.constant && !m.need);
      item.label.classList.toggle('need', !!m.need);
      for (const e of [item.label, item.line, item.dot, item.grip]) {  // a variable has its slider's colour
        e.classList.toggle('tinted', !!item.tint);
        if (item.tint) e.style.setProperty('--part', item.tint); else e.style.removeProperty('--part');
      }
      item.label.title = m.need ? 'Requirement. Point at it to see all it changes, click to see it in the code' : `${m.constant ? 'Constant' : 'Variable'}${m.says ? `: ${m.says}` : ''}. Point at it to see all it changes, click to change it`;
      next.set(m.key, item);
    }
    for (const [key, item] of items) if (!next.has(key)) for (const e of [item.label, item.line, item.dot, item.grip]) e.remove();
    items = next;
  }

  function make(key) {
    const item = { key, label: Object.assign(document.createElement('button'), { type: 'button', hidden: true }), line: svg('line'), dot: svg('circle'), grip: svg('g') };
    item.dot.setAttribute('r', 3);
    makeGrip(item);
    item.label.onpointerenter = item.label.onfocus = () => { layer.dataset.on = ''; for (const e of [item.label, item.line, item.dot, item.grip]) e.classList.add('on'); ctx.point(key); };
    item.label.onpointerleave = item.label.onblur = () => {
      if (item.pulling) return; delete layer.dataset.on; for (const e of [item.label, item.line, item.dot, item.grip]) e.classList.remove('on'); ctx.point(undefined, key); ctx.redraw(); };
    item.label.onclick = () => ctx.open(item, () => item.label.getBoundingClientRect());
    lines.append(item.line, item.dot, item.grip);
    layer.append(item.label);
    return item;
  }

  // an arrow at the dot, along the way the surface goes: pulled, the size follows
  function makeGrip(item) {
    const { grip } = item;
    grip.setAttribute('class', 'grip');
    grip.style.display = 'none';
    for (const [name, d] of [['reach', 'M-24 0H24'], ['arrow', 'M-20 0H20M-20 0l6-5M-20 0l6 5M20 0l-6-5M20 0l-6 5']]) {
      const path = svg('path');
      path.setAttribute('class', name);
      path.setAttribute('d', d);
      grip.append(path);
    }
    grip.onpointerenter = () => item.label.onpointerenter();
    grip.onpointerleave = () => item.label.onpointerleave();
    grip.onpointerdown = e => {
      if (e.button || !item.spot?.rate) return;
      e.preventDefault();
      const start = world(item.spot), { rate } = item.spot, tip = world({ ...item.spot, at: item.spot.at.map((v, k) => v + item.spot.out[k]) });
      const out = tip.sub(start).normalize();
      // how far out along the surface's way the pointer is
      const along = e => {
        const r = ctx.canvas.getBoundingClientRect(), ray = new THREE.Raycaster();
        ray.setFromCamera(new THREE.Vector2((e.clientX - r.left) / r.width * 2 - 1, 1 - (e.clientY - r.top) / r.height * 2), ctx.camera);
        const { origin, direction: d } = ray.ray, w = start.clone().sub(origin), b = out.dot(d);
        return (b * w.dot(d) - w.dot(out)) / Math.max(1e-6, 1 - b * b);
      };
      const first = along(e), pull = ctx.pull(item);
      if (!pull) return;
      // steps that suit how near the model is: about a pixel or two each, a whole one from afar
      const v = start.clone().project(ctx.camera), box = ctx.canvas.getBoundingClientRect();
      const pixel = Math.abs(along({ clientX: box.left + (v.x + 1) / 2 * box.width + across(item)[0], clientY: box.top + (1 - v.y) / 2 * box.height + across(item)[1] }) / rate);
      const fine = pull.whole ? 1 : [0.1, 0.5, 1, 5].find(s => s >= pixel * 0.7) ?? 5;
      let value = pull.from;
      item.pulling = true;
      grip.setPointerCapture(e.pointerId);
      layer.classList.add('pulling');
      ctx.point(undefined, item.key);  // the shape itself shows it now
      const move = e => {
        const step = e.shiftKey && !pull.whole ? 0.1 : fine;
        const wanted = pull.from + (along(e) - first) / rate;
        const next = Math.min(pull.max, Math.max(pull.min, +(Math.round(wanted / step) * step).toFixed(6)));
        if (next === value) return;
        value = next;
        item.shift = (value - pull.from) * rate;
        pull.to(value);
        ctx.redraw();
      };
      const end = keep => {
        grip.onpointermove = grip.onpointerup = grip.onpointercancel = null;
        removeEventListener('keydown', key, true);
        layer.classList.remove('pulling');
        item.pulling = false;
        if (!keep) item.shift = 0;
        item.label.onpointerleave();
        pull.end(keep);
        ctx.redraw();
      };
      const key = e => { if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); end(false); } };
      addEventListener('keydown', key, true);
      grip.onpointermove = move;
      grip.onpointerup = () => end(value !== pull.from);
      grip.onpointercancel = () => end(false);
    };
  }
  // the way of a surface on the screen, a pixel long, and how much of it the eye sees: 0 when it comes straight at it
  function across(item) {
    const { width, height } = ctx.canvas.getBoundingClientRect(), a = world(item.spot), b = world({ ...item.spot, at: item.spot.at.map((v, k) => v + item.spot.out[k]) });
    if (!a || !b) return [0, 0, 0];
    const sideways = b.clone().sub(a).cross(a.clone().sub(ctx.camera.position).normalize()).length();
    const [p, q] = [a, b].map(v => v.clone().project(ctx.camera)), dx = (q.x - p.x) / 2 * width, dy = -(q.y - p.y) / 2 * height, long = Math.hypot(dx, dy) || 1;
    return [dx / long, dy / long, sideways];
  }

  // one after the other, the server builds one at a time
  async function look() {
    if (looking) return;
    looking = true;
    try {
      let refused = 0;
      while (any() || wanted) {
        const now = ctx.state();
        if (now !== id) { id = now; refused = 0; for (const item of items.values()) item.found = false; }
        const next = [...items.values()].find(i => !i.found && (wanted || asked(i)));
        tell();
        if (!next || !now) break;
        if (ctx.busy()) { await wait(400); continue; }
        const result = await ctx.find(next.key).catch(() => undefined);
        if (ctx.state() !== now) continue;
        if (!result) {  // not now: something is being built, or a size is pointed at. Not for ever, a code it can't try stays so
          if (++refused > 40) { next.found = true; refused = 0; }
          await wait(500);
          continue;
        }
        refused = 0;
        Object.assign(next, { found: true, error: result.error, shapes: result.parts ?? [], fresh: true });
        // choosing looks through all that was found: not after each when they come at once, as an example's do
        if (asked(next)) { if (performance.now() - chose > 400) choose(); else late = true; }
        wanted?.();
      }
    } finally { looking = false; }
    if (late) choose();
    tell();
  }
  const wait = ms => new Promise(r => setTimeout(r, ms));

  let chose = -Infinity, late = false;
  function choose() {
    late = false;
    const known = [...items.values()].filter(i => i.shapes && asked(i));
    const all = spots(known.map(i => i.shapes.filter(s => !part || s.name === part)));
    known.forEach((item, i) => { item.spots = all[i]; });
    for (const item of known) if (item.fresh) { item.fresh = false; item.shift = 0; }
    see();
    ctx.redraw();
    chose = performance.now();
  }

  const names = list => list.length > 4 ? `${list.slice(0, 3).join(', ')} and ${list.length - 3} more` : list.join(', ');
  function tell() {
    const all = [...items.values()].filter(asked), left = all.filter(i => !i.found).length;
    for (const [kind, button] of Object.entries(toggles)) {
      const mine = all.filter(i => kindOf(i) === kind), missing = mine.filter(i => !i.found).length;
      const none = mine.filter(i => i.found && !i.error && !i.shapes?.length).map(i => i.name), unknown = mine.filter(i => i.found && (i.error || !i.shapes)).map(i => i.name);
      button.setAttribute('aria-busy', !!missing && ctx.built());
      button.title = [titles[kind], ...!ctx.built() ? [] : missing ? [`Finding what each changes, ${mine.length - missing} of ${mine.length}…`]
        : [none.length && `No effect on the shape: ${names(none)}`, unknown.length && `Couldn’t find it for ${names(unknown)}`]].filter(Boolean).join('\n');
    }
    // beside the buttons only when nothing is named
    note.textContent = !any() || !ctx.built() ? '' : !all.length ? `This model has no ${kinds(' or ')}`
      : part && !left && !all.some(i => i.shapes?.some(s => s.name === part)) ? `None of the ${kinds(' and ')} changes ${part.replaceAll('_', ' ')}` : '';
    note.hidden = !note.textContent;
  }

  // the first of its places in sight, once the camera is still: this looks through the whole model
  const world = s => ctx.root(s.part)?.localToWorld(new THREE.Vector3(...s.at));
  // A few milliseconds at a time, a frame can come in between
  function see() {
    clearTimeout(seeing);
    const run = ++sights;
    seeing = setTimeout(async () => {
      const still = () => run === sights && !layer.hidden && ![...items.values()].some(i => i.pulling);
      if (!still()) return;
      const { width, height } = ctx.canvas.getBoundingClientRect(), chosen = [];
      let since = performance.now();
      for (const item of [...items.values()].filter(asked)) {
        // clear of the edges, where the labels go when the model fills the view, sooner than anywhere on the screen
        const inView = (s, edge) => {
          const v = world(s)?.project(ctx.camera), x = v && (v.x + 1) / 2 * width, y = v && (1 - v.y) / 2 * height;
          return !!v && x > edge && x < width - edge && y > 0 && y < height;
        };
        const all = item.spots ?? [], middle = all.filter(s => inView(s, 110)), edges = all.filter(s => !middle.includes(s) && inView(s, 0));
        // the one it has first: a label stays where it is while it can
        const order = [...middle.filter(s => s === item.spot), ...middle.filter(s => s !== item.spot), ...edges];
        let seen;
        for (const s of order) {
          if (performance.now() - since > 5) {
            await wait(0);
            if (!still()) return;
            since = performance.now();
          }
          if (ctx.sees(world(s).add(new THREE.Vector3(...s.out).multiplyScalar(0.05)))) { seen = s; break; }
        }
        chosen.push([item, seen ?? order[0] ?? all.find(s => world(s)), !seen]);
      }
      for (const [item, spot, behind] of chosen) Object.assign(item, { spot, behind });
      // a wall is measured from one side to the other, and either can be the one in sight
      for (const m of marks) {
        const seen = m.points.find(p => ctx.sees(p));
        Object.assign(m, { at: seen ?? m.points[0], behind: !seen });
      }
      place();
    }, 120);
  }

  function place() {
    if (layer.hidden) return;
    // another view, or parts that moved: other places are in sight
    const view = [...ctx.camera.matrixWorldInverse.elements, ...ctx.camera.projectionMatrix.elements, ...[...items.values()].flatMap(i => i.spots?.[0] && world(i.spots[0])?.toArray() || [])].map(v => v.toFixed(3)).join();
    if (view !== looked) { looked = view; see(); }
    const { width, height } = ctx.canvas.getBoundingClientRect(), box = ctx.main.getBoundingClientRect();
    const onScreen = p => { const v = p.clone().project(ctx.camera); return [(v.x + 1) / 2 * width, (1 - v.y) / 2 * height]; };
    const size = ctx.size(), corners = [0, 1, 2, 3, 4, 5, 6, 7].map(i => onScreen(new THREE.Vector3(i & 1 ? size.max.x : size.min.x, i & 2 ? size.max.y : size.min.y, i & 4 ? size.max.z : size.min.z)));
    const [left, right] = [Math.min(...corners.map(c => c[0])), Math.max(...corners.map(c => c[0]))];
    const shown = [];
    for (const mark of marks) {
      const at = onScreen(mark.at), on = ctx.together() && at[0] > -20 && at[0] < width + 20 && at[1] > -20 && at[1] < height + 20;
      mark.label.hidden = !on;
      mark.line.style.display = mark.dot.style.display = on ? '' : 'none';
      if (!on) continue;
      mark.width ??= mark.label.offsetWidth;
      shown.push({ item: mark, at });
    }
    for (const item of items.values()) {
      // while it is pulled, and until it is built, where the surface has gone
      const p = asked(item) && item.spot && world(item.shift ? { ...item.spot, at: item.spot.at.map((v, k) => v + item.spot.out[k] * item.shift) } : item.spot), at = p && onScreen(p);
      const on = !!at && at[0] > -20 && at[0] < width + 20 && at[1] > -20 && at[1] < height + 20;
      item.label.hidden = !on;
      item.line.style.display = item.dot.style.display = on ? '' : 'none';
      const [x, y, sideways] = on && item.spot.rate && !item.behind && ctx.pulls(item.key) ? across(item) : [0, 0, 0];
      const grips = sideways > 0.2 || item.pulling;
      item.grip.style.display = grips ? '' : 'none';
      if (grips) item.grip.setAttribute('transform', `translate(${at[0].toFixed(1)} ${at[1].toFixed(1)}) rotate(${(Math.atan2(y, x) * 180 / Math.PI).toFixed(1)})`);
      if (!on) continue;
      item.width ??= item.label.offsetWidth;
      shown.push({ item, at });
    }
    // while one is pointed at they all stay where they are, or it could go from under the pointer: the hint takes room, and sizes are still found
    const seenFrom = [...ctx.camera.matrixWorldInverse.elements, ...ctx.camera.projectionMatrix.elements].map(v => v.toFixed(3)).concat(width, height).join();
    if ('on' in layer.dataset && seenFrom === laid) {
      for (const { item, at } of shown) {
        if (item.put) draw(item, at); else hide(item);
      }
      return;
    }
    laid = seenFrom;
    for (const item of [...items.values(), ...marks]) item.put = undefined;
    const step = 28;
    const panels = [...ctx.main.querySelectorAll('#layers, #tools, #cube, #toggle-drawn, #timing, #result, #hint')].map(e => e.getBoundingClientRect()).filter(r => r.width && r.height)
      .map(r => ({ x: r.left - box.left, y: r.top - box.top, right: r.right - box.left, bottom: r.bottom - box.top }));
    // the icons down the left side, which the labels stay beside
    const strip = Math.max(0, ...[...ctx.main.querySelectorAll('#shapes, #influence')].map(e => e.getBoundingClientRect()).filter(r => r.width).map(r => r.right - box.left));
    // a column beside the model, between the panels above and below it
    const column = (side, widest) => {
      const x = side === 'left' ? Math.max(left - 34, strip + widest + 12) : Math.min(right + 34, width - widest - 12);  // the edge towards the model
      const [from, to] = side === 'left' ? [x - widest, x] : [x, x + widest];
      let top = 14, bottom = height - 14;
      for (const p of panels) {
        if (p.x > to || p.right < from) continue;
        if ((p.y + p.bottom) / 2 < height / 2) top = Math.max(top, p.bottom + 8); else bottom = Math.min(bottom, p.y - 8);
      }
      return { x, top, bottom, holds: Math.max(0, Math.floor((bottom - top) / step)) };
    };
    // no more than there is room for: a requirement that fails stays, a size of a surface out of sight goes first
    const widest = Math.max(0, ...shown.map(s => s.item.width)), holds = { left: column('left', widest).holds, right: column('right', widest).holds };
    const rank = ({ item }) => item.label.classList.contains('failed') ? 0 : item.points ? 1 : item.behind ? 3 : 2;
    for (const { item } of [...shown].sort((a, b) => rank(a) - rank(b)).slice(Math.max(holds.left + holds.right, 1))) {
      hide(item);
      shown.splice(shown.findIndex(s => s.item === item), 1);
    }
    // half of them on each side of the model, by where they point, or more where there is more room
    shown.sort((a, b) => a.at[0] - b.at[0]);
    const half = Math.min(holds.left, Math.max(Math.ceil(shown.length / 2), shown.length - holds.right));
    for (const [side, list] of [['left', shown.slice(0, half)], ['right', shown.slice(half)]]) {
      if (!list.length) continue;
      list.sort((a, b) => a.at[1] - b.at[1]);
      const { x, top, bottom } = column(side, Math.max(...list.map(s => s.item.width)));
      const ys = spread(list.map(s => s.at[1] - 12), step, top, bottom - 24);
      list.forEach(({ item, at }, i) => {
        item.put = { side, x, y: ys[i] };
        draw(item, at);
      });
    }
  }
  function hide(item) {
    item.label.hidden = true;
    for (const e of [item.line, item.dot, item.grip]) if (e) e.style.display = 'none';
  }
  // the label where it was put, with its line to a place on the screen
  function draw(item, at) {
    const { side, x, y } = item.put;
    item.label.style.transform = `translate(${Math.round(side === 'left' ? x - item.width : x)}px, ${Math.round(y)}px)`;
    for (const [k, v] of Object.entries({ x1: x, y1: y + 12, x2: at[0], y2: at[1] })) item.line.setAttribute(k, v.toFixed(1));
    item.dot.setAttribute('cx', at[0].toFixed(1));
    item.dot.setAttribute('cy', at[1].toFixed(1));
    for (const e of [item.label, item.line, item.dot, item.grip]) e?.classList.toggle('behind', !!item.behind);
  }

  function show() {
    layer.hidden = !any() && !marks.length;
    if (any()) { take(); choose(); look(); }
    tell();
    ctx.redraw();
  }
  const turn = (kind, to) => { on[kind] = to; toggles[kind].setAttribute('aria-pressed', to); };
  for (const [kind, button] of Object.entries(toggles)) {
    button.onclick = () => { turn(kind, !on[kind]); localStorage.setItem(`influence.${kind}`, on[kind] ? 'on' : 'off'); if (!on[kind]) ctx.point(undefined); show(); ctx.toggled(); };
    turn(kind, (localStorage.getItem(`influence.${kind}`) ?? localStorage.getItem('influence')) === 'on');  // `influence` was one switch for both
  }
  tell();

  return {
    // after each poll, and when a size changes
    update() { if (any()) { layer.hidden = false; take(); look(); } else if (wanted) take(); },
    values() { if (any()) { take(); ctx.redraw(); } },
    place,  // with each frame
    // another part is selected, or none: whether that changes what is shown
    selected() {
      if (ctx.part() === part) return;
      part = ctx.part();
      if (any()) { choose(); tell(); ctx.toggled(); }
    },
    // the requirements to show: [{ key, name, text, failed, picked, points, look() }]
    needs(list) {
      for (const m of marks) for (const e of [m.label, m.line, m.dot]) e.remove();
      marks = list.map(n => {
        const label = Object.assign(document.createElement('button'), { type: 'button', hidden: true, title: 'Requirement, click to see it in the code', onclick: n.look });
        label.append(Object.assign(document.createElement('b'), { textContent: n.name }), ` ${n.text}`);
        const mark = { key: n.key, points: n.points.map(p => new THREE.Vector3(...p)), label, line: svg('line'), dot: svg('circle') };
        mark.at = mark.points[0];
        mark.dot.setAttribute('r', 3);
        for (const e of [label, mark.line, mark.dot]) { e.classList.add('need', n.failed ? 'failed' : 'met'); e.classList.toggle('on', !!n.picked); }
        lines.append(mark.line, mark.dot);
        layer.append(label);
        return mark;
      });
      layer.hidden = !any() && !marks.length;
      see();
      ctx.redraw();
    },
    pointed: () => [...items.values()].find(i => i.label.classList.contains('on') && !i.label.hidden)?.label,  // the label pointed at
    constants: () => on.constants,
    // the sizes that change the surface at a point of a part, told again as they are found: tell({ items, edges, left }).
    // `edges` move only what is round it, found at `rim`, points on its edges. Without a part it stops
    shaping(part, at, out, rim, tell) {
      if (!part) { wanted = undefined; return; }
      take();
      const mine = wanted = () => {
        if (wanted !== mine) return;
        const all = [...items.values()];
        const changes = (i, points, out) => i.found && !!i.shapes?.some(s => s.name === part && points.some(p => covers(s.positions, p, out)));
        const own = all.filter(i => changes(i, [at], out));
        tell({ items: own, edges: all.filter(i => !own.includes(i) && changes(i, rim)), left: all.filter(i => !i.found).length });
      };
      look().then(() => mine());
      mine();
    },
    open(item, anchor) { ctx.open(item, anchor); },
    point: ctx.point,
    clear() { for (const item of items.values()) for (const e of [item.label, item.line, item.dot, item.grip]) e.remove(); items.clear(); id = undefined; tell(); },
  };
}
