// The model's constants and variables on the model, `pipe = 22`, each beside the surfaces it changes, with a line to one of them.
// The server finds those one by one, building a draft with each a little larger (see /nudge), so the labels come in as they are found.

import * as THREE from 'three';

const cell = 3; // mm: the surfaces are looked at in cubes this large
const least = 0.12; // mm a surface goes out for one more of the size: less, and pulling it would throw the size about
const svg = tag => document.createElementNS('http://www.w3.org/2000/svg', tag);

// places on the surfaces a size changes, those that the fewest others change first: { part, at, out }, `out` away from the material.
// With `rate`, how many mm the surface goes out for one more of the size, where it can be pulled by it.
// shapes: for every size, [{ name, positions, rates }], positions as triangles, a rate for each
export function spots(shapes) {
  const cells = shapes.map(parts => {
    const all = new Map();
    for (const { name, positions: p, rates } of parts) {
      for (let i = 0; i + 8 < p.length; i += 9) {
        const [ux, uy, uz, vx, vy, vz] = [
          p[i + 3] - p[i],
          p[i + 4] - p[i + 1],
          p[i + 5] - p[i + 2],
          p[i + 6] - p[i],
          p[i + 7] - p[i + 1],
          p[i + 8] - p[i + 2],
        ];
        const n = [uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx],
          area = Math.hypot(...n) / 2;
        if (!(area > 0)) continue;
        const c = [0, 1, 2].map(k => (p[i + k] + p[i + 3 + k] + p[i + 6 + k]) / 3);
        const key = [name, ...c.map(v => Math.floor(v / cell))].join();
        const here = all.get(key) ?? { part: name, area: 0, best: 0 };
        here.area += area;
        const rate = rates?.[i / 9],
          pulls = Math.abs(rate) >= least,
          good = pulls ? 1000 * area : area; // sooner one that can be pulled
        if (good > here.best)
          [here.best, here.at, here.out, here.rate] = [good, c, n.map(v => v / (2 * area)), pulls ? rate : undefined]; // a real point of the surface, not a middle beside it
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
      const pulls = all.filter(c => c.rate),
        own = pulls.length ? pulls : all;
      const area = own.reduce((sum, c) => sum + c.area, 0),
        middle = [0, 1, 2].map(k => own.reduce((sum, c) => sum + c.at[k] * c.area, 0) / area);
      const taken = [own.reduce((best, c) => (far(c.at, middle) < far(best.at, middle) ? c : best))];
      while (taken.length < Math.min(14, own.length)) {
        taken.push(
          own.map(c => [Math.min(...taken.map(t => far(c.at, t.at))), c]).reduce((a, b) => (b[0] > a[0] ? b : a))[1],
        );
      }
      return taken;
    };
    const counts = [...new Set(list.map(c => c.shared))].sort((a, b) => a - b).slice(0, 4);
    return counts
      .flatMap(n => some(list.filter(c => c.shared === n)))
      .map(({ part, at, out, rate }) => ({ part, at, out, rate }));
  });
}

// The whole length a size stands for, through one of its places: a width from one side to the other, a radius from the middle
// to the round surface, a height from where it starts. undefined when the surface doesn't go out as far as the size grows, or half of that
// on both sides, as with an angle or a number of teeth. value: the size when the shapes were made.
// { out, both, long, feet }: `both` when the two ends move, feet: [{ at, side, clear }], places to draw it from: a corner of the
// surface, with the way that leads off the shape there, and how many mm further the shape goes that way, for a line past all of it
export function span(shapes, { part, at, out, rate }, value) {
  const both = Math.abs(Math.abs(rate) - 0.5) < 0.012;
  if (!(value > 0) || !(both || Math.abs(Math.abs(rate) - 1) < 0.024)) return;
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2],
    cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const unit = a => {
    const long = Math.hypot(...a) || 1;
    return a.map(v => v / long);
  };
  // two ways across it, one of them level
  let u = Math.abs(out[2]) > 0.9 ? unit(cross([0, 1, 0], out)) : unit(cross([0, 0, 1], out)),
    v = cross(out, u);
  const depth = dot(at, out),
    other = depth - Math.sign(rate) * value,
    near = 0.1 + 0.012 * value;
  const surface = [],
    bends = [],
    corners = [];
  let opposite = false;
  for (const { name, positions: p, rates } of shapes) {
    if (name !== part) continue;
    for (let i = 0; i + 8 < p.length; i += 9) {
      corners.push([p[i], p[i + 1], p[i + 2]]);
      const has = rates?.[i / 9];
      if (!(Math.abs(has - rate) < 0.03)) continue;
      const a = [p[i], p[i + 1], p[i + 2]],
        b = [p[i + 3], p[i + 4], p[i + 5]],
        c = [p[i + 6], p[i + 7], p[i + 8]];
      const n = unit(
          cross(
            b.map((x, k) => x - a[k]),
            c.map((x, k) => x - a[k]),
          ),
        ),
        faces = dot(n, out),
        deep = (dot(a, out) + dot(b, out) + dot(c, out)) / 3;
      if (faces > 0.99 && Math.abs(deep - depth) < near) surface.push({ n, corners: [a, b, c] });
      else if (faces < -0.98 && Math.abs(deep - other) < near + 0.02 * value) opposite = true;
      else if (faces > 0.7 && faces < 0.95 && Math.abs(deep - depth) < value)
        bends.push(unit(n.map((x, k) => x - faces * out[k])));
    }
  }
  if (both && !opposite) return;
  const feet = [],
    past = (at, side) => corners.reduce((most, c) => Math.max(most, dot(c, side)), -Infinity) - dot(at, side);
  // beside the surface, and past the shape where it goes further
  const add = (at, side) => {
    feet.push({ at, side, clear: 0 });
    const clear = past(at, side);
    if (clear > 0.5 && clear < 1.5 * value) feet.push({ at, side, clear });
  };
  if (bends.length) {
    // round: through its middle, at one end of it. A ball has no ends
    if (bends.every(b => Math.abs(dot(b, bends[0])) > 0.99)) {
      [u, v] = [bends[0], unit(cross(out, bends[0]))];
      const flat = surface
        .filter(t => dot(t.n, out) > 0.9999)
        .flatMap(t => t.corners)
        .filter(c => Math.abs(dot(c, u) - dot(at, u)) < 0.3 * value);
      if (flat.length) {
        const [us, vs] = [u, v].map(w => flat.map(c => dot(c, w))),
          middle = (Math.min(...us) + Math.max(...us)) / 2;
        for (const [end, side] of [
          [Math.min(...vs), -1],
          [Math.max(...vs), 1],
        ]) {
          const at = [0, 1, 2].map(k => out[k] * depth + u[k] * middle + v[k] * end);
          add(
            at,
            v.map(x => x * side),
          );
          // a thick round is in the way of its own middle: in front of it, and behind
          if (both && rate > 0)
            for (const way of [u, u.map(x => -x)])
              feet.push({ at, side: way, clear: Math.max(value / 2, past(at, way)) });
        }
      }
    }
  } else {
    // flat: at its corners
    for (const [x, y] of [
      [1, 1],
      [1, -1],
      [-1, 1],
      [-1, -1],
    ]) {
      const side = unit(u.map((_, k) => x * u[k] + y * v[k]));
      let best,
        most = -Infinity;
      for (const { corners } of surface)
        for (const c of corners) if (dot(c, side) > most) [best, most] = [c, dot(c, side)];
      if (best) add(best, side);
    }
  }
  if (!feet.length) feet.push({ at, side: [0, 0, 0], clear: 0 });
  return { out, both, long: value, feet };
}

// whether one of the triangles is at this point, and faces the same way if that is given: a round surface's are a little off it
export function covers(p, at, out) {
  const v = k => [p[k] - at[0], p[k + 1] - at[1], p[k + 2] - at[2]],
    dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]],
    less = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  for (let i = 0; i + 8 < p.length; i += 9) {
    const corners = [v(i), v(i + 3), v(i + 6)],
      [a, b, c] = corners,
      n = cross(less(b, a), less(c, a)),
      long = Math.hypot(...n);
    if (!(long > 0) || (out && dot(n, out) < 0.9 * long) || Math.abs(dot(a, n)) > 0.1 * long) continue;
    // within the three sides, or a tenth of a millimetre past them
    if (
      corners.every((q, k) => {
        const side = less(corners[(k + 1) % 3], q);
        return (
          dot(
            cross(
              side,
              q.map(x => -x),
            ),
            n,
          ) >=
          -0.1 * long * Math.hypot(...side)
        );
      })
    )
      return true;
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
  const toggles = {
    variables: document.querySelector('#influence-variables'),
    constants: document.querySelector('#influence-constants'),
  };
  const note = document.querySelector('#influence-note');
  const on = {};
  const any = () => on.variables || on.constants;
  const kinds = word =>
    Object.keys(toggles)
      .filter(k => on[k])
      .join(word);
  const kindOf = item => (item.constant ? 'constants' : 'variables');
  // the advanced ones stay off the model, as they are folded away in the panel, until the setting asks for them
  const advanced = document.querySelector('#advanced-names');
  const tucked = item => !!item.advanced && !advanced.checked;
  const asked = item => on[kindOf(item)] && !tucked(item);
  const layer = Object.assign(document.createElement('div'), { id: 'names', hidden: true });
  const lines = svg('svg');
  lines.setAttribute('aria-hidden', true);
  layer.append(lines);
  ctx.canvas.after(layer); // under the panels
  // part: the selected one, then only what changes it is shown, on it
  let marks = []; // the requirements, where they were measured: { key, points, label, line, dot }, points of the scene
  let items = new Map(); // by key: { key, name, value, constant, shapes, error, spots, spot, label, line, dot }
  let part,
    looking = false,
    laid,
    id,
    seeing,
    looked,
    sights = 0,
    wanted; // wanted: told as sizes are found, for a surface that was clicked

  // the sizes now, each keeping what was found for it until something newer is
  function take() {
    const now = ctx.model(),
      same = new Map();
    for (const m of now) same.set(m.name, (same.get(m.name) ?? 0) + 1);
    const next = new Map();
    for (const m of now) {
      const item = items.get(m.key) ?? make(m.key);
      Object.assign(item, { need: undefined, tint: undefined, constant: undefined, advanced: undefined }, m, {
        name: same.get(m.name) > 1 && m.group ? `${m.group}.${m.name}` : m.name,
      });
      const text = `${item.name} = ${item.value}`;
      if (item.label.textContent !== text) {
        item.label.replaceChildren(
          Object.assign(document.createElement('b'), { textContent: item.name }),
          ` = ${item.value}`,
        );
        item.width = undefined;
      }
      item.label.classList.toggle('constant', !!m.constant && !m.need);
      item.label.classList.toggle('need', !!m.need);
      for (const e of [item.label, item.line, item.dot, item.grip]) {
        // a variable has its slider's colour
        e.classList.toggle('tinted', !!item.tint);
        if (item.tint) e.style.setProperty('--part', item.tint);
        else e.style.removeProperty('--part');
      }
      item.label.title = m.need
        ? 'Requirement. Point at it to see all it changes, click to see it in the code'
        : `${m.constant ? 'Constant' : 'Variable'}${m.says ? `: ${m.says}` : ''}. Point at it to see all it changes, click to change it`;
      next.set(m.key, item);
    }
    for (const [key, item] of items)
      if (!next.has(key)) for (const e of [item.label, item.line, item.dot, item.grip]) e.remove();
    items = next;
  }

  function make(key) {
    const item = {
      key,
      label: Object.assign(document.createElement('button'), { type: 'button', hidden: true }),
      line: svg('line'),
      dot: svg('circle'),
      grip: svg('g'),
    };
    item.dot.setAttribute('r', 3);
    makeGrip(item);
    item.label.onpointerenter = item.label.onfocus = () => {
      layer.dataset.on = '';
      for (const e of [item.label, item.line, item.dot, item.grip]) e.classList.add('on');
      ctx.point(key);
    };
    item.label.onpointerleave = item.label.onblur = () => {
      if (item.pulling) return;
      delete layer.dataset.on;
      for (const e of [item.label, item.line, item.dot, item.grip]) e.classList.remove('on');
      ctx.point(undefined, key);
      ctx.redraw();
    };
    item.label.onclick = () => ctx.open(item, () => item.label.getBoundingClientRect());
    lines.append(item.line, item.dot, item.grip);
    layer.append(item.label);
    return item;
  }

  // an arrow along the whole size, or a short one at the dot where that can't be drawn: pulled, the size follows
  function makeGrip(item) {
    const { grip } = item;
    grip.setAttribute('class', 'grip');
    grip.style.display = 'none';
    item.paths = {};
    for (const name of ['reach', 'ends', 'arrow', 'heads']) {
      const path = (item.paths[name] = svg('path'));
      path.setAttribute('class', name);
      grip.append(path);
    }
    grip.onpointerenter = () => item.label.onpointerenter();
    grip.onpointerleave = () => item.label.onpointerleave();
    grip.onpointerdown = e => {
      if (e.button || !item.spot?.rate) return;
      e.preventDefault();
      const whole = item.whole,
        start = whole ? whole.tip.clone() : world(item.spot),
        out = wayOf(item.spot, item.spot.out);
      let { rate } = item.spot;
      if (whole) {
        // by the end that was taken: with both moving, the other one goes the other way
        const away = p => {
          const [x, y] = onScreen(p),
            r = ctx.canvas.getBoundingClientRect();
          return Math.hypot(e.clientX - r.left - x, e.clientY - r.top - y);
        };
        if (item.span.both && away(whole.start) < away(whole.tip)) {
          start.copy(whole.start);
          rate = -rate;
        }
      }
      // how far out along the surface's way the pointer is
      const along = e => {
        const r = ctx.canvas.getBoundingClientRect(),
          ray = new THREE.Raycaster();
        ray.setFromCamera(
          new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2),
          ctx.camera,
        );
        const { origin, direction: d } = ray.ray,
          w = start.clone().sub(origin),
          b = out.dot(d);
        return (b * w.dot(d) - w.dot(out)) / Math.max(1e-6, 1 - b * b);
      };
      const first = along(e),
        pull = ctx.pull(item);
      if (!pull) return;
      // steps that suit how near the model is: about a pixel or two each, a whole one from afar
      const v = start.clone().project(ctx.camera),
        box = ctx.canvas.getBoundingClientRect();
      const pixel = Math.abs(
        along({
          clientX: box.left + ((v.x + 1) / 2) * box.width + across(item)[0],
          clientY: box.top + ((1 - v.y) / 2) * box.height + across(item)[1],
        }) / rate,
      );
      const fine = pull.whole ? 1 : ([0.1, 0.5, 1, 5].find(s => s >= pixel * 0.7) ?? 5);
      let value = pull.from;
      item.pulling = true;
      grip.setPointerCapture(e.pointerId);
      layer.classList.add('pulling');
      ctx.point(undefined, item.key); // the shape itself shows it now
      const move = e => {
        const step = e.shiftKey && !pull.whole ? 0.1 : fine;
        const wanted = pull.from + (along(e) - first) / rate;
        const next = Math.min(pull.max, Math.max(pull.min, +(Math.round(wanted / step) * step).toFixed(6)));
        if (next === value) return;
        value = next;
        pull.to(value);
        ctx.redraw();
      };
      const end = keep => {
        grip.onpointermove = grip.onpointerup = grip.onpointercancel = null;
        removeEventListener('keydown', key, true);
        layer.classList.remove('pulling');
        item.pulling = false;
        item.label.onpointerleave();
        pull.end(keep);
        ctx.redraw();
      };
      const key = e => {
        if (e.key === 'Escape') {
          e.preventDefault();
          e.stopPropagation();
          end(false);
        }
      };
      addEventListener('keydown', key, true);
      grip.onpointermove = move;
      grip.onpointerup = () => end(value !== pull.from);
      grip.onpointercancel = () => end(false);
    };
  }
  // the way of a surface on the screen, a pixel long, and how much of it the eye sees: 0 when it comes straight at it
  function across(item) {
    const a = world(item.spot),
      way = a && wayOf(item.spot, item.spot.out);
    if (!a) return [0, 0, 0];
    const sideways = way.clone().cross(a.clone().sub(ctx.camera.position).normalize()).length();
    const p = onScreen(a),
      q = onScreen(a.add(way)),
      dx = q[0] - p[0],
      dy = q[1] - p[1],
      long = Math.hypot(dx, dy) || 1;
    return [dx / long, dy / long, sideways];
  }
  const onScreen = p => {
    const { width, height } = ctx.canvas.getBoundingClientRect(),
      v = p.clone().project(ctx.camera);
    return [((v.x + 1) / 2) * width, ((1 - v.y) / 2) * height];
  };
  // a way of a part, in the scene
  const wayOf = (s, way) => world({ part: s.part, at: way }).sub(world({ part: s.part, at: [0, 0, 0] }));
  // one pixel there, in mm
  const pixel = at =>
    (2 * ctx.camera.position.distanceTo(at) * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2))) /
    (ctx.canvas.clientHeight || 1);
  // how far the surface has gone since it was found there, with the size as it is now
  const gone = (item, s) =>
    s.rate && Number.isFinite(s.from) && Number.isFinite(+item.value) ? (item.value - s.from) * s.rate : 0;

  // the whole size in the scene, from `start` to `tip`, a little beside the shape: further off for one that has another in its place
  function lay(item, s, span, foot, row = 0) {
    if (!ctx.root(s.part)) return;
    const out = wayOf(s, span.out),
      side = wayOf(s, foot.side),
      shift = gone(item, s);
    const long = span.long + shift / s.rate,
      back = out.clone().multiplyScalar(-Math.sign(s.rate) * long);
    const corner = world({ part: s.part, at: foot.at }).addScaledVector(out, shift),
      px = pixel(corner),
      off = side.lengthSq() ? foot.clear + (18 + 20 * row) * px : 0;
    const tip = corner.clone().addScaledVector(side, off);
    return { tip, start: tip.clone().add(back), corner, back, side, off, px };
  }
  const far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
  const shortest = 44; // pixels: a size smaller than that on the screen has the short arrow
  function drawWhole(item) {
    const { tip, start, corner, back, side, off, px } = item.whole,
      { paths } = item;
    const text = p =>
        onScreen(p)
          .map(v => v.toFixed(1))
          .join(' '),
      line = (a, b) => `M${text(a)}L${text(b)}`;
    // the heads are cones seen from the camera: shorter as they turn towards it
    const way = back.clone().normalize(),
      wide = way
        .clone()
        .cross(tip.clone().sub(ctx.camera.position))
        .normalize()
        .multiplyScalar(4.5 * px);
    const head = (end, way) => {
      const base = end.clone().addScaledVector(way, 13 * px);
      return `M${text(end)}L${text(base.clone().add(wide))}L${text(base.sub(wide))}Z`;
    };
    const inward = 10 * px; // the line stops within the heads, or its end would be blunt
    paths.arrow.setAttribute(
      'd',
      line(tip.clone().addScaledVector(way, inward), start.clone().addScaledVector(way, -inward)),
    );
    paths.heads.setAttribute('d', head(tip, way) + head(start, way.clone().negate()));
    paths.ends.setAttribute(
      'd',
      off
        ? [corner, corner.clone().add(back)]
            .map(c => line(c.clone().addScaledVector(side, 3 * px), c.clone().addScaledVector(side, off + 6 * px)))
            .join('')
        : '',
    );
    paths.reach.setAttribute('d', line(tip, start));
    item.grip.removeAttribute('transform');
  }
  function drawShort(item, at, x, y) {
    const { paths } = item;
    paths.reach.setAttribute('d', 'M-24 0H24');
    paths.arrow.setAttribute('d', 'M-20 0H20M-20 0l6-5M-20 0l6 5M20 0l-6-5M20 0l-6 5');
    paths.heads.setAttribute('d', '');
    paths.ends.setAttribute('d', '');
    item.grip.setAttribute(
      'transform',
      `translate(${at[0].toFixed(1)} ${at[1].toFixed(1)}) rotate(${((Math.atan2(y, x) * 180) / Math.PI).toFixed(1)})`,
    );
  }

  // where the whole size is seen best: { s, span, foot }, long on the screen, not behind the shape, and beside it sooner than over it
  async function measure(item, breathe) {
    const { width, height } = ctx.canvas.getBoundingClientRect(),
      size = ctx.size(),
      middle = onScreen(size.getCenter(new THREE.Vector3())),
      all = [],
      had = new Set();
    for (const s of item.spots ?? []) {
      if (!s.rate) continue;
      if (!('span' in s)) {
        if (!(await breathe())) return;
        s.span = span(item.shapes, s, s.from);
      }
      if (!s.span) continue;
      for (const foot of s.span.feet) {
        const key = values => values.map(v => v.toFixed?.(1) ?? v).join(),
          id = key([s.part, foot.clear > 0, ...foot.side, ...s.out]),
          place = key([id, ...foot.at]);
        if (had.has(place)) continue;
        had.add(place);
        const laid = lay(item, s, s.span, foot);
        if (!laid) continue;
        const [a, b] = [onScreen(laid.tip), onScreen(laid.start)],
          long = far(a, b);
        if (long < shortest || [a, b].some(([x, y]) => x < 8 || x > width - 8 || y < 8 || y > height - 8)) continue;
        const beside = Math.min(1, far([(a[0] + b[0]) / 2, (a[1] + b[1]) / 2], middle) / (height / 2));
        // the one it has stays while it is about as good
        const same = item.best?.id === id;
        all.push({
          id,
          s,
          span: s.span,
          foot,
          laid,
          score: long * (1 + 0.6 * beside) * (!laid.off ? 0.4 : foot.clear ? 0.7 : 1) * (same ? 1.5 : 1),
        });
      }
    }
    let best;
    for (const one of all.sort((a, b) => b.score - a.score).slice(0, 24)) {
      if (best && best.score >= one.score) break;
      let seen = 0;
      for (const t of [0.03, 0.35, 0.65, 0.97]) {
        if (!(await breathe())) return;
        if (ctx.sees(one.laid.tip.clone().lerp(one.laid.start, t))) seen++;
      }
      one.score *= 0.1 + (0.9 * seen) / 4;
      if (seen > 1 && !(best?.score >= one.score)) best = one;
    }
    return best;
  }
  // sizes along the same line go beside each other
  function rows(chosen) {
    const lines = [];
    for (const c of chosen) {
      if (!c.best) continue;
      const { s, span, foot } = c.best;
      for (c.best.row = 0; ; c.best.row++) {
        const laid = lay(c.item, s, span, foot, c.best.row),
          a = onScreen(laid.tip),
          b = onScreen(laid.start),
          long = far(a, b) || 1,
          way = [(b[0] - a[0]) / long, (b[1] - a[1]) / long];
        const along = p => (p[0] - a[0]) * way[0] + (p[1] - a[1]) * way[1],
          beside = p => Math.abs((p[0] - a[0]) * way[1] - (p[1] - a[1]) * way[0]);
        const taken = lines.some(
          ([p, q]) =>
            beside(p) < 12 &&
            beside(q) < 12 &&
            Math.max(along(p), along(q)) > 4 &&
            Math.min(along(p), along(q)) < long - 4,
        );
        if (taken && c.best.row < 4 && foot.side.some(v => v)) continue;
        lines.push([a, b]);
        break;
      }
    }
  }

  // one after the other, the server builds the next ones meanwhile
  async function look() {
    if (looking) return;
    looking = true;
    try {
      let refused = 0;
      while (any() || wanted) {
        const now = ctx.state();
        if (now !== id) {
          id = now;
          refused = 0;
          for (const item of items.values()) item.found = false;
        }
        const left = [...items.values()].filter(i => !i.found && (wanted || asked(i))),
          next = left[0];
        tell();
        if (!next || !now) break;
        if (ctx.busy()) {
          await wait(400);
          continue;
        }
        const result = await ctx
          .find(
            next.key,
            left.slice(1, 9).map(i => i.key),
          )
          .catch(() => undefined);
        if (ctx.state() !== now) continue;
        if (!result) {
          // not now: something is being built, or a size is pointed at. Not for ever, a code it can't try stays so
          if (++refused > 40) {
            next.found = true;
            refused = 0;
          }
          await wait(500);
          continue;
        }
        refused = 0;
        Object.assign(next, {
          found: true,
          error: result.error,
          shapes: result.parts ?? [],
          from: ctx.model().find(m => m.key === next.key)?.built,
        });
        // choosing looks through all that was found: not after each when they come at once, as an example's do
        if (asked(next)) {
          if (performance.now() - chose > 400) choose();
          else late = true;
        }
        wanted?.();
      }
    } finally {
      looking = false;
    }
    if (late) choose();
    tell();
  }
  const wait = ms => new Promise(r => setTimeout(r, ms));

  let chose = -Infinity,
    late = false;
  function choose() {
    late = false;
    const known = [...items.values()].filter(i => i.shapes && asked(i));
    const all = spots(known.map(i => i.shapes.filter(s => !part || s.name === part)));
    known.forEach((item, i) => {
      item.spots = all[i].map(s => ({ ...s, from: item.from }));
    });
    see();
    ctx.redraw();
    chose = performance.now();
  }

  function tell() {
    const all = [...items.values()].filter(asked),
      left = all.filter(i => !i.found).length,
      some = [...items.values()].some(i => on[kindOf(i)] && tucked(i)); // left out, so nothing is said of them
    for (const [kind, button] of Object.entries(toggles)) {
      const mine = all.filter(i => kindOf(i) === kind),
        missing = mine.filter(i => !i.found).length;
      button.setAttribute('aria-busy', !!missing && ctx.built());
    }
    // beside the buttons only when nothing is named
    note.textContent =
      !any() || !ctx.built()
        ? ''
        : !all.length
          ? `This model has no ${kinds(' or ')}${some ? ' but advanced ones' : ''}`
          : part && !left && !all.some(i => i.shapes?.some(s => s.name === part))
            ? `None of the ${kinds(' and ')}${some ? ' shown' : ''} changes ${part.replaceAll('_', ' ')}`
            : '';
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
      const { width, height } = ctx.canvas.getBoundingClientRect(),
        chosen = [];
      let since = performance.now();
      const breathe = async () => {
        if (performance.now() - since <= 5) return true;
        await wait(0);
        since = performance.now();
        return still();
      };
      for (const item of [...items.values()].filter(asked)) {
        // clear of the edges, where the labels go when the model fills the view, sooner than anywhere on the screen
        const inView = (s, edge) => {
          const v = world(s)?.project(ctx.camera),
            x = v && ((v.x + 1) / 2) * width,
            y = v && ((1 - v.y) / 2) * height;
          return !!v && x > edge && x < width - edge && y > 0 && y < height;
        };
        const all = item.spots ?? [],
          middle = all.filter(s => inView(s, 110)),
          edges = all.filter(s => !middle.includes(s) && inView(s, 0));
        // the one it has first: a label stays where it is while it can
        const order = [...middle.filter(s => s === item.spot), ...middle.filter(s => s !== item.spot), ...edges];
        let seen;
        for (const s of order) {
          if (!(await breathe())) return;
          if (ctx.sees(world(s).add(new THREE.Vector3(...s.out).multiplyScalar(0.05)))) {
            seen = s;
            break;
          }
        }
        const best = ctx.pulls(item.key) ? await measure(item, breathe) : undefined;
        if (!still()) return;
        chosen.push({
          item,
          best,
          spot: best?.s ?? seen ?? order[0] ?? all.find(s => world(s)),
          behind: !best && !seen,
        });
      }
      rows(chosen);
      for (const { item, best, spot, behind } of chosen) Object.assign(item, { best, span: best?.span, spot, behind });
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
    const view = [
      ...ctx.camera.matrixWorldInverse.elements,
      ...ctx.camera.projectionMatrix.elements,
      ...[...items.values()].flatMap(i => (i.spots?.[0] && world(i.spots[0])?.toArray()) || []),
    ]
      .map(v => v.toFixed(3))
      .join();
    if (view !== looked) {
      looked = view;
      see();
    }
    const { width, height } = ctx.canvas.getBoundingClientRect(),
      box = ctx.main.getBoundingClientRect();
    const size = ctx.size(),
      corners = [0, 1, 2, 3, 4, 5, 6, 7].map(i =>
        onScreen(
          new THREE.Vector3(
            i & 1 ? size.max.x : size.min.x,
            i & 2 ? size.max.y : size.min.y,
            i & 4 ? size.max.z : size.min.z,
          ),
        ),
      );
    let [left, right] = [Math.min(...corners.map(c => c[0])), Math.max(...corners.map(c => c[0]))];
    const shown = [];
    for (const mark of marks) {
      const at = onScreen(mark.at),
        on = ctx.together() && at[0] > -20 && at[0] < width + 20 && at[1] > -20 && at[1] < height + 20;
      mark.label.hidden = !on;
      mark.line.style.display = mark.dot.style.display = on ? '' : 'none';
      if (!on) continue;
      mark.width ??= mark.label.offsetWidth;
      shown.push({ item: mark, at });
    }
    for (const item of items.values()) {
      // where the surface has gone, until it is built with the size as it is now
      const shift = item.spot && gone(item, item.spot),
        p =
          asked(item) &&
          item.spot &&
          world({ ...item.spot, at: item.spot.at.map((v, k) => v + item.spot.out[k] * shift) });
      let at = p && onScreen(p);
      // the whole size, with its name's line to the middle of it
      item.whole = p && item.best ? lay(item, item.spot, item.best.span, item.best.foot, item.best.row) : undefined;
      if (item.whole) {
        const a = onScreen(item.whole.tip),
          b = onScreen(item.whole.start),
          middle = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
        if (
          (far(a, b) < shortest && !item.pulling) ||
          middle[0] < 0 ||
          middle[0] > width ||
          middle[1] < 0 ||
          middle[1] > height
        )
          item.whole = undefined;
        else {
          at = middle;
          [left, right] = [Math.min(left, a[0] + 16, b[0] + 16), Math.max(right, a[0] - 16, b[0] - 16)]; // the names go beside the arrows too
        }
      }
      const on = !!at && at[0] > -20 && at[0] < width + 20 && at[1] > -20 && at[1] < height + 20;
      item.label.hidden = !on;
      item.line.style.display = item.dot.style.display = on ? '' : 'none';
      const [x, y, sideways] = on && item.spot.rate && !item.behind && ctx.pulls(item.key) ? across(item) : [0, 0, 0];
      const grips = (on && !!item.whole) || sideways > 0.2 || item.pulling;
      item.grip.style.display = grips ? '' : 'none';
      if (grips) {
        if (item.whole) drawWhole(item);
        else drawShort(item, at, x, y);
      }
      if (!on) continue;
      item.width ??= item.label.offsetWidth;
      shown.push({ item, at });
    }
    // while one is pointed at they all stay where they are, or it could go from under the pointer: sizes are still being found
    const seenFrom = [...ctx.camera.matrixWorldInverse.elements, ...ctx.camera.projectionMatrix.elements]
      .map(v => v.toFixed(3))
      .concat(width, height)
      .join();
    if ('on' in layer.dataset && seenFrom === laid) {
      for (const { item, at } of shown) {
        if (item.put) draw(item, at);
        else hide(item);
      }
      return;
    }
    laid = seenFrom;
    for (const item of [...items.values(), ...marks]) item.put = undefined;
    const step = 28;
    const panels = [
      ...ctx.main.querySelectorAll('#layers, #bevel, .tool, #views, #cube, #toggle-drawn, #timing, #result'),
    ]
      .map(e => e.getBoundingClientRect())
      .filter(r => r.width && r.height)
      .map(r => ({ x: r.left - box.left, y: r.top - box.top, right: r.right - box.left, bottom: r.bottom - box.top }));
    // the icons down the right side, which the labels stay beside
    const strip = Math.max(
      0,
      ...[...ctx.main.querySelectorAll('#right > *')]
        .map(e => e.getBoundingClientRect())
        .filter(r => r.width)
        .map(r => box.right - r.left),
    );
    // a column beside the model, between the panels above and below it
    const column = (side, widest) => {
      const x = side === 'left' ? Math.max(left - 34, widest + 12) : Math.min(right + 34, width - strip - widest - 12); // the edge towards the model
      const [from, to] = side === 'left' ? [x - widest, x] : [x, x + widest];
      let top = 14,
        bottom = height - 14;
      for (const p of panels) {
        if (p.x > to || p.right < from) continue;
        if ((p.y + p.bottom) / 2 < height / 2) top = Math.max(top, p.bottom + 8);
        else bottom = Math.min(bottom, p.y - 8);
      }
      return { x, top, bottom, holds: Math.max(0, Math.floor((bottom - top) / step)) };
    };
    // no more than there is room for: a requirement that fails stays, a size of a surface out of sight goes first
    const widest = Math.max(0, ...shown.map(s => s.item.width)),
      holds = { left: column('left', widest).holds, right: column('right', widest).holds };
    const rank = ({ item }) => (item.label.classList.contains('failed') ? 0 : item.points ? 1 : item.behind ? 3 : 2);
    for (const { item } of [...shown].sort((a, b) => rank(a) - rank(b)).slice(Math.max(holds.left + holds.right, 1))) {
      hide(item);
      shown.splice(
        shown.findIndex(s => s.item === item),
        1,
      );
    }
    // half of them on each side of the model, by where they point, or more where there is more room
    shown.sort((a, b) => a.at[0] - b.at[0]);
    const half = Math.min(holds.left, Math.max(Math.ceil(shown.length / 2), shown.length - holds.right));
    for (const [side, list] of Object.entries({ left: shown.slice(0, half), right: shown.slice(half) })) {
      if (!list.length) continue;
      list.sort((a, b) => a.at[1] - b.at[1]);
      const { x, top, bottom } = column(side, Math.max(...list.map(s => s.item.width)));
      const ys = spread(
        list.map(s => s.at[1] - 12),
        step,
        top,
        bottom - 24,
      );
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
    for (const [k, v] of Object.entries({ x1: x, y1: y + 12, x2: at[0], y2: at[1] }))
      item.line.setAttribute(k, v.toFixed(1));
    item.dot.setAttribute('cx', at[0].toFixed(1));
    item.dot.setAttribute('cy', at[1].toFixed(1));
    for (const e of [item.label, item.line, item.dot, item.grip]) e?.classList.toggle('behind', !!item.behind);
  }

  function show() {
    layer.hidden = !any() && !marks.length;
    if (any()) {
      take();
      choose();
      look();
    }
    tell();
    ctx.redraw();
  }
  const turn = (kind, to) => {
    on[kind] = to;
    toggles[kind].setAttribute('aria-pressed', to);
  };
  for (const [kind, button] of Object.entries(toggles)) {
    button.onclick = () => {
      turn(kind, !on[kind]);
      localStorage.setItem(`influence.${kind}`, on[kind] ? 'on' : 'off');
      if (!on[kind]) ctx.point(undefined);
      show();
      ctx.toggled();
    };
    turn(kind, (localStorage.getItem(`influence.${kind}`) ?? localStorage.getItem('influence')) === 'on'); // `influence` was one switch for both
  }
  advanced.checked = localStorage.getItem('influence.advanced') === 'on';
  advanced.onchange = () => {
    localStorage.setItem('influence.advanced', advanced.checked ? 'on' : 'off');
    show();
  };
  tell();

  return {
    // after each poll, and when a size changes
    update() {
      if (any()) {
        layer.hidden = false;
        take();
        look();
      } else if (wanted) take();
    },
    values() {
      if (any()) {
        take();
        ctx.redraw();
      }
    },
    place, // with each frame
    // another part is selected, or none: whether that changes what is shown
    selected() {
      if (ctx.part() === part) return;
      part = ctx.part();
      if (any()) {
        choose();
        tell();
        ctx.toggled();
      }
    },
    // the requirements to show: [{ key, name, text, failed, picked, points, look() }]
    needs(list) {
      for (const m of marks) for (const e of [m.label, m.line, m.dot]) e.remove();
      marks = list.map(n => {
        const label = Object.assign(document.createElement('button'), {
          type: 'button',
          hidden: true,
          title: 'Requirement, click to see it in the code',
          onclick: n.look,
        });
        label.append(Object.assign(document.createElement('b'), { textContent: n.name }), ` ${n.text}`);
        const mark = {
          key: n.key,
          points: n.points.map(p => new THREE.Vector3(...p)),
          label,
          line: svg('line'),
          dot: svg('circle'),
        };
        mark.at = mark.points[0];
        mark.dot.setAttribute('r', 3);
        for (const e of [label, mark.line, mark.dot]) {
          e.classList.add('need', n.failed ? 'failed' : 'met');
          e.classList.toggle('on', !!n.picked);
        }
        lines.append(mark.line, mark.dot);
        layer.append(label);
        return mark;
      });
      layer.hidden = !any() && !marks.length;
      see();
      ctx.redraw();
    },
    constants: () => on.constants,
    // the sizes that change the surface at a point of a part, told again as they are found: tell({ items, edges, left }).
    // `edges` move only what is round it, found at `rim`, points on its edges. Without a part it stops
    shaping(part, at, out, rim, tell) {
      if (!part) {
        wanted = undefined;
        return;
      }
      take();
      const mine = (wanted = () => {
        if (wanted !== mine) return;
        const all = [...items.values()];
        const changes = (i, points, out) =>
          i.found && !!i.shapes?.some(s => s.name === part && points.some(p => covers(s.positions, p, out)));
        const own = all.filter(i => changes(i, [at], out));
        tell({
          items: own,
          edges: all.filter(i => !own.includes(i) && changes(i, rim)),
          left: all.filter(i => !i.found).length,
        });
      });
      look().then(() => mine());
      mine();
    },
    open(item, anchor) {
      ctx.open(item, anchor);
    },
    point: ctx.point,
    clear() {
      for (const item of items.values()) for (const e of [item.label, item.line, item.dot, item.grip]) e.remove();
      items.clear();
      id = undefined;
      tell();
    },
  };
}
