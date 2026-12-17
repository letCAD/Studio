// finds the surfaces of one model that are somewhere else in another one

const near = 0.07; // mm, above the meshing error of a draft
const cell = 3;

const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

// squared distance, after Ericson, Real-Time Collision Detection
function distance2(p, [a, b, c]) {
  const ab = sub(b, a), ac = sub(c, a), ap = sub(p, a);
  const to = (o, d, t) => { const q = sub(p, [o[0] + d[0] * t, o[1] + d[1] * t, o[2] + d[2] * t]); return dot(q, q); };
  const d1 = dot(ab, ap), d2 = dot(ac, ap);
  if (d1 <= 0 && d2 <= 0) return dot(ap, ap);
  const bp = sub(p, b), d3 = dot(ab, bp), d4 = dot(ac, bp);
  if (d3 >= 0 && d4 <= d3) return dot(bp, bp);
  const vc = d1 * d4 - d3 * d2;
  if (vc <= 0 && d1 >= 0 && d3 <= 0) return to(a, ab, d1 / (d1 - d3));
  const cp = sub(p, c), d5 = dot(ab, cp), d6 = dot(ac, cp);
  if (d6 >= 0 && d5 <= d6) return dot(cp, cp);
  const vb = d5 * d2 - d1 * d6;
  if (vb <= 0 && d2 >= 0 && d6 <= 0) return to(a, ac, d2 / (d2 - d6));
  const va = d3 * d6 - d5 * d4;
  if (va <= 0 && d4 >= d3 && d5 >= d6) return to(b, sub(c, b), (d4 - d3) / (d4 - d3 + d5 - d6));
  const n = 1 / (va + vb + vc), v = vb * n, w = vc * n;
  return to([a[0] + ab[0] * v, a[1] + ab[1] * v, a[2] + ab[2] * v], ac, w);
}

const key = (x, y, z) => (x + 500) * 1e6 + (y + 500) * 1e3 + z + 500;

function triangles(positions) {
  const list = [];
  for (let i = 0; i < positions.length; i += 9) list.push([0, 3, 6].map(k => [positions[i + k], positions[i + k + 1], positions[i + k + 2]]));
  return list;
}

function makeGrid(list) {
  const grid = new Map();
  for (const t of list) {
    const [lo, hi] = [Math.min, Math.max].map((f, s) => [0, 1, 2].map(k => Math.floor((f(t[0][k], t[1][k], t[2][k]) + (s ? near : -near)) / cell)));
    for (let x = lo[0]; x <= hi[0]; x++) for (let y = lo[1]; y <= hi[1]; y++) for (let z = lo[2]; z <= hi[2]; z++) {
      const k = key(x, y, z);
      if (grid.has(k)) grid.get(k).push(t); else grid.set(k, [t]);
    }
  }
  return grid;
}

// cut in two until every side is short enough
function split(list, side) {
  const done = [];
  const todo = [...list];
  while (todo.length) {
    const t = todo.pop();
    const sides = [0, 1, 2].map(i => { const d = sub(t[i], t[(i + 1) % 3]); return dot(d, d); });
    const i = sides.indexOf(Math.max(...sides));
    if (sides[i] < side * side) { done.push(t); continue; }
    const [a, b, c] = [t[i], t[(i + 1) % 3], t[(i + 2) % 3]];
    const m = [0, 1, 2].map(k => (a[k] + b[k]) / 2);
    todo.push([a, m, c], [m, b, c]);
  }
  return done;
}

function area([a, b, c]) {
  const u = sub(b, a), v = sub(c, a);
  return Math.hypot(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]) / 2;
}

function moved(list, grid, shift) {
  return list.filter(t => away(center(t), grid, shift));
}

const center = t => [0, 1, 2].map(k => (t[0][k] + t[1][k] + t[2][k]) / 3);

function away(point, grid, shift) {
  const p = [0, 1, 2].map(k => point[k] + shift[k]);
  const around = grid.get(key(...p.map(v => Math.floor(v / cell)))) ?? [];
  return !around.some(o => distance2(p, o) < near * near);
}

// smaller triangles where the change begins, for a clean border
function refine(list, grid, shift) {
  const [whole, border] = [[], []];
  for (const t of list) {
    const c = center(t);
    const tests = [c, ...t.map(p => p.map((v, k) => v * 0.9 + c[k] * 0.1))].map(p => away(p, grid, shift));
    if (tests.every(Boolean)) whole.push(t); else if (tests.some(Boolean)) border.push(t);
  }
  return [...whole, ...moved(split(border, 0.5), grid, shift)];
}

function middle(list) {
  const points = list.flat();
  return [0, 1, 2].map(k => (points.reduce((m, p) => Math.min(m, p[k]), Infinity) + points.reduce((m, p) => Math.max(m, p[k]), -Infinity)) / 2);
}

// parts: [{ name, before, after }] with plain triangle positions. Gives { name: positions of the changed surfaces }
export function changes(parts, anchorsBefore, anchorsAfter) {
  // how far each anchor moved, per axis: a part that moved with one of them only moved
  const moves = ['x', 'y', 'z'].map(k => [0, ...(anchorsBefore?.[k] ?? []).map((a, i) => anchorsAfter[k][i] - a)]);
  const results = parts.map(({ name, before, after }) => {
    const [list, next] = [split(triangles(before), 2.5), triangles(after)];
    const grid = makeGrid(next);
    const [m, n] = [middle(list), middle(next)];
    // a part that only moves along has not changed, so line it up in the way that leaves the least
    const shifts = [[0, 0, 0], ...moves[2].flatMap(z => moves[1].flatMap(y => moves[0].map(x => [x, y, z]))), sub(n, m)];
    const tried = new Map(shifts.map(s => [s.map(v => v.toFixed(4)).join(), s]));
    let best;
    let still;
    for (const shift of tried.values()) {
      const found = moved(list, grid, shift);
      const size = found.reduce((sum, t) => sum + area(t), 0);
      still ??= { shift, size };
      if (!best || size < best.size - 1) best = { shift, size };
    }
    return { name, best, still, list, grid };
  });
  // when nothing changes shape, show what moves
  const use = results.some(r => r.best.size > 0.5) ? 'best' : 'still';
  return results.filter(r => r[use].size > 0.5).map(r => ({ name: r.name, moves: use === 'still', positions: new Float32Array(refine(r.list, r.grid, r[use].shift).flat(2)) }));
}
