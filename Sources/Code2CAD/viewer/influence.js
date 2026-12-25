// The model's constants and variables on the model, `pipe = 22`, each beside the surfaces it changes, with a line to one of them.
// The server finds those one by one, building a draft with each a little larger (see /nudge), so the labels come in as they are found.

import * as THREE from 'three';

const cell = 3;  // mm: the surfaces are looked at in cubes this large
const svg = tag => document.createElementNS('http://www.w3.org/2000/svg', tag);

// places on the surfaces a size changes, those that the fewest others change first: { part, at, out }, `out` away from the material.
// shapes: for every size, [{ name, positions }], positions as triangles
export function spots(shapes) {
  const cells = shapes.map(parts => {
    const all = new Map();
    for (const { name, positions: p } of parts) {
      for (let i = 0; i + 8 < p.length; i += 9) {
        const [ux, uy, uz, vx, vy, vz] = [p[i + 3] - p[i], p[i + 4] - p[i + 1], p[i + 5] - p[i + 2], p[i + 6] - p[i], p[i + 7] - p[i + 1], p[i + 8] - p[i + 2]];
        const n = [uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx], area = Math.hypot(...n) / 2;
        if (!(area > 0)) continue;
        const c = [0, 1, 2].map(k => (p[i + k] + p[i + 3 + k] + p[i + 6 + k]) / 3);
        const key = [name, ...c.map(v => Math.floor(v / cell))].join();
        const here = all.get(key) ?? { part: name, area: 0, best: 0 };
        here.area += area;
        if (area > here.best) [here.best, here.at, here.out] = [area, c, n.map(v => v / (2 * area))];  // a real point of the surface, not a middle beside it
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
    const some = own => {
      const area = own.reduce((sum, c) => sum + c.area, 0), middle = [0, 1, 2].map(k => own.reduce((sum, c) => sum + c.at[k] * c.area, 0) / area);
      const taken = [own.reduce((best, c) => far(c.at, middle) < far(best.at, middle) ? c : best)];
      while (taken.length < Math.min(14, own.length)) {
        taken.push(own.map(c => [Math.min(...taken.map(t => far(c.at, t.at))), c]).reduce((a, b) => b[0] > a[0] ? b : a)[1]);
      }
      return taken;
    };
    const counts = [...new Set(list.map(c => c.shared))].sort((a, b) => a - b).slice(0, 4);
    return counts.flatMap(n => some(list.filter(c => c.shared === n))).map(({ part, at, out }) => ({ part, at, out }));
  });
}

// how far down each label goes so that none covers another, as near to where they want to be as they can, in order
export function spread(wanted, height, top, bottom) {
  const out = [];
  wanted.forEach((y, i) => out.push(Math.max(y, top, i ? out[i - 1] + height : top)));
  for (let i = out.length - 1, most = bottom; i >= 0; i--, most -= height) out[i] = Math.min(out[i], most);
  return out.map(y => Math.max(y, top));
}

// ctx: { camera, main, canvas, model(), state(), find(key), busy(), sees(point), built(), root(part), size(), point(key), open(item, box), redraw() }
export function influence(ctx) {
  const toggle = document.querySelector('#influence'), note = document.querySelector('#influence-note');
  const layer = Object.assign(document.createElement('div'), { id: 'names', hidden: true });
  const lines = svg('svg');
  lines.setAttribute('aria-hidden', true);
  layer.append(lines);
  ctx.canvas.after(layer);  // under the panels
  let items = new Map();  // by key: { key, name, value, constant, shapes, error, spots, spot, label, line, dot }
  let looking = false, id, seeing, looked;

  // the sizes now, each keeping what was found for it until something newer is
  function take() {
    const now = ctx.model(), same = new Map();
    for (const m of now) same.set(m.name, (same.get(m.name) ?? 0) + 1);
    const next = new Map();
    for (const m of now) {
      const item = items.get(m.key) ?? make(m.key);
      Object.assign(item, m, { name: same.get(m.name) > 1 && m.group ? `${m.group}.${m.name}` : m.name });
      const text = `${item.name} = ${item.value}`;
      if (item.label.textContent !== text) {
        item.label.replaceChildren(Object.assign(document.createElement('b'), { textContent: item.name }), ` = ${item.value}`);
        item.width = undefined;
      }
      item.label.classList.toggle('constant', !!m.constant);
      item.label.title = `${m.constant ? 'Constant' : 'Variable'}${m.says ? `: ${m.says}` : ''}. Point at it to see all it changes, click to change it`;
      next.set(m.key, item);
    }
    for (const [key, item] of items) if (!next.has(key)) for (const e of [item.label, item.line, item.dot]) e.remove();
    items = next;
  }

  function make(key) {
    const item = { key, label: Object.assign(document.createElement('button'), { type: 'button', hidden: true }), line: svg('line'), dot: svg('circle') };
    item.dot.setAttribute('r', 3);
    item.label.onpointerenter = item.label.onfocus = () => { layer.dataset.on = ''; for (const e of [item.label, item.line, item.dot]) e.classList.add('on'); ctx.point(key); };
    item.label.onpointerleave = item.label.onblur = () => { delete layer.dataset.on; for (const e of [item.label, item.line, item.dot]) e.classList.remove('on'); ctx.point(undefined, key); };
    item.label.onclick = () => ctx.open(item, () => item.label.getBoundingClientRect());
    lines.append(item.line, item.dot);
    layer.append(item.label);
    return item;
  }

  // one after the other, the server builds one at a time
  async function look() {
    if (looking) return;
    looking = true;
    try {
      let refused = 0;
      while (toggle.checked) {
        const now = ctx.state();
        if (now !== id) { id = now; refused = 0; for (const item of items.values()) item.found = false; }
        const next = [...items.values()].find(i => !i.found);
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
        Object.assign(next, { found: true, error: result.error, shapes: result.parts ?? [] });
        choose();
      }
    } finally { looking = false; }
    tell();
  }
  const wait = ms => new Promise(r => setTimeout(r, ms));

  function choose() {
    const known = [...items.values()].filter(i => i.shapes);
    const all = spots(known.map(i => i.shapes));
    known.forEach((item, i) => { item.spots = all[i]; });
    see();
    ctx.redraw();
  }

  const names = list => list.length > 4 ? `${list.slice(0, 3).join(', ')} and ${list.length - 3} more` : list.join(', ');
  function tell() {
    const all = [...items.values()], left = all.filter(i => !i.found).length, none = all.filter(i => i.found && !i.error && !i.shapes?.length).map(i => i.name);
    const unknown = all.filter(i => i.found && (i.error || !i.shapes)).map(i => i.name);
    note.textContent = !toggle.checked || !ctx.built() ? '' : !all.length ? 'This model has no constants or variables' : left ? `Finding what each changes, ${all.length - left} of ${all.length}…`
      : [none.length && `No effect on the shape: ${names(none)}`, unknown.length && `Couldn’t find it for ${names(unknown)}`].filter(Boolean).join('. ');
    note.hidden = !note.textContent;
  }

  // the first of its places in sight, once the camera is still: this looks through the whole model
  const world = s => ctx.root(s.part)?.localToWorld(new THREE.Vector3(...s.at));
  function see() {
    clearTimeout(seeing);
    seeing = setTimeout(() => {
      if (layer.hidden) return;
      const { width, height } = ctx.canvas.getBoundingClientRect();
      for (const item of items.values()) {
        // clear of the edges, where the labels go when the model fills the view, sooner than anywhere on the screen
        const inView = (s, edge) => {
          const v = world(s)?.project(ctx.camera), x = v && (v.x + 1) / 2 * width, y = v && (1 - v.y) / 2 * height;
          return !!v && x > edge && x < width - edge && y > 0 && y < height;
        };
        const inSight = s => { const p = world(s); return !!p && ctx.sees(p.add(new THREE.Vector3(...s.out).multiplyScalar(0.05))); };
        if (item.spot && item.spots?.includes(item.spot) && inView(item.spot, 110) && inSight(item.spot)) { item.behind = false; continue; }
        const all = item.spots ?? [], seen = all.find(s => inView(s, 110) && inSight(s)) ?? all.find(s => inView(s, 0) && inSight(s));
        item.spot = seen ?? all.find(s => inView(s, 0)) ?? all.find(s => world(s));
        item.behind = !seen;
      }
      place();
    }, 120);
  }

  function place() {
    if (layer.hidden) return;
    // another view, or parts that moved: other places are in sight
    const view = [...ctx.camera.matrixWorldInverse.elements, ...ctx.camera.projectionMatrix.elements, ...[...items.values()].flatMap(i => i.spot && world(i.spot)?.toArray() || [])].map(v => v.toFixed(3)).join();
    if (view !== looked) { looked = view; see(); }
    const { width, height } = ctx.canvas.getBoundingClientRect(), box = ctx.main.getBoundingClientRect();
    const onScreen = p => { const v = p.clone().project(ctx.camera); return [(v.x + 1) / 2 * width, (1 - v.y) / 2 * height]; };
    const size = ctx.size(), corners = [0, 1, 2, 3, 4, 5, 6, 7].map(i => onScreen(new THREE.Vector3(i & 1 ? size.max.x : size.min.x, i & 2 ? size.max.y : size.min.y, i & 4 ? size.max.z : size.min.z)));
    const [left, right] = [Math.min(...corners.map(c => c[0])), Math.max(...corners.map(c => c[0]))];
    const shown = [];
    for (const item of items.values()) {
      const p = item.spot && world(item.spot), at = p && onScreen(p);
      const on = !!at && at[0] > -20 && at[0] < width + 20 && at[1] > -20 && at[1] < height + 20;
      item.label.hidden = !on;
      item.line.style.display = item.dot.style.display = on ? '' : 'none';
      if (!on) continue;
      item.width ??= item.label.offsetWidth;
      shown.push({ item, at });
    }
    // half of them on each side of the model, by where they point
    shown.sort((a, b) => a.at[0] - b.at[0]);
    const half = Math.ceil(shown.length / 2), step = 28;
    const panels = [...ctx.main.querySelectorAll('#layers, #shapes, #tools, #cube, #toggle-drawn, #timing, #result, #hint')].map(e => e.getBoundingClientRect()).filter(r => r.width && r.height)
      .map(r => ({ x: r.left - box.left, y: r.top - box.top, right: r.right - box.left, bottom: r.bottom - box.top }));
    for (const [side, list] of [['left', shown.slice(0, half)], ['right', shown.slice(half)]]) {
      if (!list.length) continue;
      list.sort((a, b) => a.at[1] - b.at[1]);
      const widest = Math.max(...list.map(s => s.item.width));
      const x = side === 'left' ? Math.max(left - 34, widest + 12) : Math.min(right + 34, width - widest - 12);  // the edge towards the model
      const [from, to] = side === 'left' ? [x - widest, x] : [x, x + widest];
      // between the panels above and below that column
      let top = 14, bottom = height - 14;
      for (const p of panels) {
        if (p.x > to || p.right < from) continue;
        if ((p.y + p.bottom) / 2 < height / 2) top = Math.max(top, p.bottom + 8); else bottom = Math.min(bottom, p.y - 8);
      }
      if (bottom - top < step * list.length) [top, bottom] = [14, height - 14];
      const ys = spread(list.map(s => s.at[1] - 12), step, top, bottom - 24);
      list.forEach(({ item, at }, i) => {
        const y = ys[i];
        item.label.style.transform = `translate(${Math.round(side === 'left' ? x - item.width : x)}px, ${Math.round(y)}px)`;
        for (const [k, v] of Object.entries({ x1: x, y1: y + 12, x2: at[0], y2: at[1] })) item.line.setAttribute(k, v.toFixed(1));
        item.dot.setAttribute('cx', at[0].toFixed(1));
        item.dot.setAttribute('cy', at[1].toFixed(1));
        for (const e of [item.label, item.line, item.dot]) e.classList.toggle('behind', !!item.behind);
      });
    }
  }

  function show() {
    layer.hidden = !toggle.checked;
    if (toggle.checked) { take(); see(); look(); }
    tell();
    ctx.redraw();
  }
  toggle.onchange = () => { localStorage.setItem('influence', toggle.checked ? 'on' : 'off'); if (!toggle.checked) ctx.point(undefined); show(); };
  toggle.checked = localStorage.getItem('influence') === 'on';

  return {
    // after each poll, and when a size changes
    update() { if (toggle.checked) { layer.hidden = false; take(); look(); } },
    values() { if (toggle.checked) { take(); ctx.redraw(); } },
    place,  // with each frame
    clear() { for (const item of items.values()) for (const e of [item.label, item.line, item.dot]) e.remove(); items.clear(); id = undefined; tell(); },
  };
}
