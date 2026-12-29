// What the measure tool works out, without the page: what an edge or a face is (straight, round, flat…), and how far two of them are
// apart. The page has only their triangles and lines, but the corners of those lie on the exact shape. So a circle, a cylinder
// or a flat face is found again from them, and measured as such rather than as the triangles are. What is none of these is measured on its
// triangles and marked `rough`. All in mm, in the coordinates of the model with its parts put together.
import * as THREE from 'three';

const fits = 1e-3; // how far a corner may be from the shape it is taken for: the files keep four decimals
const vector = (...p) => new THREE.Vector3(...p);
const middleOf = points => points.reduce((sum, p) => sum.add(p), vector()).divideScalar(points.length);
const lengthOf = points => points.reduce((sum, p, i) => (i ? sum + p.distanceTo(points[i - 1]) : 0), 0);
const footOnLine = (p, at, way) => at.clone().addScaledVector(way, p.clone().sub(at).dot(way));
const across = way => {
  const u = vector(Math.abs(way.x) < 0.7 ? 1 : 0, Math.abs(way.x) < 0.7 ? 0 : 1, 0)
    .cross(way)
    .normalize();
  return [u, way.clone().cross(u)];
};

// ---- what an edge is

// the circle through points seen along `way`: { center, radius }, or nothing when they aren't on one
function circleAlong(points, way) {
  const [u, v] = across(way),
    from = middleOf(points),
    flat = points.map(p => {
      const d = p.clone().sub(from);
      return [d.dot(u), d.dot(v)];
    });
  let uu = 0,
    uv = 0,
    vv = 0,
    ur = 0,
    vr = 0,
    rr = 0;
  for (const [x, y] of flat) {
    const r = x * x + y * y;
    uu += x * x;
    uv += x * y;
    vv += y * y;
    ur += x * r;
    vr += y * r;
    rr += r;
  }
  const det = uu * vv - uv * uv;
  if (det < 1e-12 * (uu + vv) ** 2) return;
  const x = (ur * vv - vr * uv) / det / 2,
    y = (vr * uu - ur * uv) / det / 2,
    radius = Math.sqrt(x * x + y * y + rr / flat.length);
  if (flat.some(p => Math.abs(Math.hypot(p[0] - x, p[1] - y) - radius) > fits)) return;
  return { center: from.addScaledVector(u, x).addScaledVector(v, y), radius };
}

// points along an edge: { kind: 'line' | 'circle' | 'curve', points, length, … }
export function edgeOf(points) {
  const first = points[0],
    last = points.at(-1),
    chord = first.distanceTo(last);
  if (chord > 1e-6) {
    const way = last.clone().sub(first).normalize();
    if (points.every(p => footOnLine(p, first, way).distanceTo(p) < fits))
      return { kind: 'line', points: [first, last], way, length: chord };
  }
  const rough = { kind: 'curve', points, length: lengthOf(points), rough: true };
  // any curve that is the same from both ends has four points on a circle, so four count only when they are evenly spread
  const steps = points.slice(1).map((p, i) => p.distanceTo(points[i]));
  if (points.length < 4 || (points.length === 4 && Math.max(...steps) > Math.min(...steps) * 1.01)) return rough;
  const [b, c] = [1, 2].map(i => points[Math.round((i * (points.length - 1)) / 3)]);
  const way = b.clone().sub(first).cross(c.clone().sub(first)).normalize();
  if (way.lengthSq() < 0.5 || points.some(p => Math.abs(p.clone().sub(first).dot(way)) > fits)) return rough;
  const circle = circleAlong(points, way);
  if (!circle) return rough;
  const sweep = steps.reduce((sum, d) => sum + 2 * Math.asin(Math.min(1, d / 2 / circle.radius)), 0);
  if (sweep > 2 * Math.PI + 0.01) return rough;
  return { kind: 'circle', points, ...circle, way, sweep, whole: chord < 1e-3, length: sweep * circle.radius };
}

// ---- what a face is

// corners: nine numbers for each of its triangles; lines: the edges of its part, as edgeOf has them, from which its own are found.
// { kind: 'flat' | 'cylinder' | 'sphere' | 'face', triangles, rim: which of the lines, edges: those, area, … }
export function faceOf(corners, lines) {
  const ids = new Map(),
    points = [],
    cell = 0.01;
  // the lines are rounded and the triangles aren't, so a corner is known in each cell it is nearly in
  const cells = p => {
    let keys = [''];
    for (const d of [p.x, p.y, p.z]) {
      const at = [...new Set([d - 1e-3, d + 1e-3].map(v => Math.floor(v / cell)))];
      keys = keys.flatMap(k => at.map(a => `${k},${a}`));
    }
    return keys;
  };
  const known = p =>
    ids
      .get(['x', 'y', 'z'].reduce((key, k) => `${key},${Math.floor(p[k] / cell)}`, ''))
      ?.find(n => points[n].distanceTo(p) < 1e-3);
  const id = p => {
    let n = known(p);
    if (n === undefined) {
      n = points.push(p) - 1;
      for (const key of cells(p)) ids.has(key) ? ids.get(key).push(n) : ids.set(key, [n]);
    }
    return n;
  };
  const triangles = [],
    sides = new Map(),
    between = (a, b) => (a < b ? `${a} ${b}` : `${b} ${a}`);
  let area = 0,
    widest = 0,
    normal = vector();
  for (let i = 0; i < corners.length; i += 9) {
    const n = [0, 3, 6].map(k => id(vector(corners[i + k], corners[i + k + 1], corners[i + k + 2]))),
      t = n.map(n => points[n]);
    triangles.push(t);
    for (const k of [0, 1, 2]) {
      const side = between(n[k], n[(k + 1) % 3]);
      sides.set(side, (sides.get(side) ?? 0) + 1);
    }
    const facing = t[1].clone().sub(t[0]).cross(t[2].clone().sub(t[0])),
      size = facing.length() / 2;
    area += size;
    if (size > widest) [widest, normal] = [size, facing.normalize()];
  }
  const rim = lines.flatMap((line, n) => {
    const on = (line.raw ?? line.points).map(known);
    return on.every(p => p !== undefined) && sides.get(between(on[0], on[1])) === 1 ? [n] : [];
  });
  const edges = rim.map(n => lines[n]),
    face = { triangles, rim, edges, area };
  const inside = middleOf(triangles.reduce((a, b) => (areaOf(b) > areaOf(a) ? b : a)));
  if (points.every(p => Math.abs(p.clone().sub(points[0]).dot(normal)) < 2 * fits)) {
    return { ...face, kind: 'flat', normal, middle: inside, roughArea: edges.some(e => e.kind !== 'line') };
  }
  face.middle = inside;
  face.roughArea = true;
  // the way a cylinder goes is that of its straight edges and square to its round ones, or square to two of its triangles
  const ways = edges.flatMap(e => (e.way ? [e.way] : []));
  for (const t of triangles.slice(0, 40)) {
    const way = t[1].clone().sub(t[0]).cross(t[2].clone().sub(t[0])).normalize().cross(normal);
    if (way.length() > 0.1) ways.push(way.normalize());
  }
  const tried = [];
  for (const way of ways) {
    if (tried.some(w => Math.abs(w.dot(way)) > 1 - 1e-9)) continue;
    tried.push(way);
    const circle = circleAlong(points, way);
    if (!circle) continue;
    const [u, v] = across(way),
      columns = [];
    for (const p of points)
      if (!columns.some(c => c.clone().sub(p).projectOnPlane(way).length() < 2 * fits)) columns.push(p);
    if (
      columns.length < 4 ||
      (columns.length < 5 && !edges.some(e => e.kind === 'circle' && Math.abs(e.radius - circle.radius) < 2 * fits))
    )
      continue;
    const far = points.map(p => p.clone().sub(circle.center).dot(way)),
      [low, high] = [Math.min(...far), Math.max(...far)];
    const turns = columns
      .map(p => {
        const d = p.clone().sub(circle.center);
        return Math.atan2(d.dot(v), d.dot(u));
      })
      .sort((a, b) => a - b);
    const gap = Math.max(...turns.map((a, i) => (i ? a - turns[i - 1] : a + 2 * Math.PI - turns.at(-1))));
    return {
      ...face,
      kind: 'cylinder',
      way,
      radius: circle.radius,
      center: circle.center.addScaledVector(way, (low + high) / 2),
      height: high - low,
      sweep: 2 * Math.PI - (gap > 1 ? gap : 0),
    };
  }
  // a cone's two rims are on a sphere too, so it needs a corner away from them
  const onRim = new Set(edges.flatMap(e => (e.raw ?? e.points).map(known)));
  const sphere = points.length > onRim.size + 3 && sphereOf(points);
  return sphere ? { ...face, kind: 'sphere', ...sphere } : { ...face, kind: 'face', rough: true };
}

const areaOf = ([a, b, c]) => b.clone().sub(a).cross(c.clone().sub(a)).length();

function sphereOf(points) {
  const from = middleOf(points),
    m = Array(9).fill(0),
    right = vector();
  let all = 0;
  for (const p of points) {
    const d = p.clone().sub(from),
      n = d.toArray(),
      r = d.lengthSq();
    for (let i = 0; i < 9; i++) m[i] += n[i % 3] * n[Math.floor(i / 3)];
    right.addScaledVector(d, r / 2);
    all += r;
  }
  const solve = new THREE.Matrix3().fromArray(m);
  if (Math.abs(solve.determinant()) < 1e-9 * all ** 3) return;
  const by = right.applyMatrix3(solve.invert()),
    radius = Math.sqrt(by.lengthSq() + all / points.length),
    center = from.add(by);
  return points.every(p => Math.abs(p.distanceTo(center) - radius) < fits)
    ? { center, radius, sweep: 2 * Math.PI }
    : undefined;
}

export const pointOf = at => ({ kind: 'point', at, points: [at] });

// ---- the nearest places of two shapes made of points, straight pieces and triangles

const onPiece = (a, b, p) => {
  const d = b.clone().sub(a),
    l = d.lengthSq();
  return a.clone().addScaledVector(d, l ? THREE.MathUtils.clamp(p.clone().sub(a).dot(d) / l, 0, 1) : 0);
};
const triangle = new THREE.Triangle();
const nearestOn = (s, p) =>
  s.length === 1
    ? s[0].clone()
    : s.length === 2
      ? onPiece(s[0], s[1], p)
      : triangle.set(s[0], s[1], s[2]).closestPointToPoint(p, vector());
const sidesOf = s =>
  s.length === 1
    ? []
    : s.length === 2
      ? [s]
      : [
          [s[0], s[1]],
          [s[1], s[2]],
          [s[2], s[0]],
        ];

function betweenPieces([a, b], [c, d]) {
  const u = b.clone().sub(a),
    v = d.clone().sub(c),
    w = a.clone().sub(c);
  const uu = u.lengthSq(),
    uv = u.dot(v),
    vv = v.lengthSq(),
    uw = u.dot(w),
    vw = v.dot(w),
    det = uu * vv - uv * uv;
  let p = a
    .clone()
    .addScaledVector(u, det > 1e-12 * uu * vv ? THREE.MathUtils.clamp((uv * vw - vv * uw) / det, 0, 1) : 0);
  const q = onPiece(c, d, p);
  p = onPiece(a, b, q);
  return [p, onPiece(c, d, p)];
}

// where a straight piece goes through a triangle
function through([a, b], [p, q, r]) {
  const n = q.clone().sub(p).cross(r.clone().sub(p)),
    da = a.clone().sub(p).dot(n),
    db = b.clone().sub(p).dot(n);
  if (da * db > 0 || da === db) return;
  const at = a.clone().lerp(b, da / (da - db));
  return triangle.set(p, q, r).containsPoint(at) ? at : undefined;
}

function betweenTwo(s, t) {
  let best = { far: Infinity };
  const take = (a, b) => {
    const far = a.distanceTo(b);
    if (far < best.far) best = { far, a, b };
  };
  for (const p of s) take(p, nearestOn(t, p));
  for (const p of t) take(nearestOn(s, p), p);
  for (const e of sidesOf(s)) for (const f of sidesOf(t)) take(...betweenPieces(e, f));
  if (t.length === 3)
    for (const e of sidesOf(s)) {
      const at = through(e, t);
      if (at) take(at, at);
    }
  if (s.length === 3)
    for (const e of sidesOf(t)) {
      const at = through(e, s);
      if (at) take(at, at);
    }
  return best;
}

// boxes in boxes round the pieces, so that only those near each other are compared
function boxed(pieces) {
  const box = new THREE.Box3();
  for (const s of pieces) for (const p of s) box.expandByPoint(p);
  if (pieces.length < 3) return { box, pieces };
  const size = box.getSize(vector()),
    axis = size.x >= size.y && size.x >= size.z ? 'x' : size.y >= size.z ? 'y' : 'z';
  const at = s => s.reduce((sum, p) => sum + p[axis], 0) / s.length,
    sorted = pieces
      .map(s => [at(s), s])
      .sort((a, b) => a[0] - b[0])
      .map(s => s[1]);
  return { box, halves: [boxed(sorted.slice(0, sorted.length >> 1)), boxed(sorted.slice(sorted.length >> 1))] };
}
const apart = (a, b) => Math.hypot(...['x', 'y', 'z'].map(k => Math.max(0, a.min[k] - b.max[k], b.min[k] - a.max[k])));
const trees = new WeakMap();
function treeOf(shape) {
  if (!trees.has(shape))
    trees.set(
      shape,
      boxed(
        shape.triangles ??
          (shape.points.length === 1 ? [shape.points] : shape.points.slice(1).map((p, i) => [shape.points[i], p])),
      ),
    );
  return trees.get(shape);
}
function search(a, b, best) {
  if (apart(a.box, b.box) >= best.far) return best;
  if (a.pieces && b.pieces) {
    for (const s of a.pieces)
      for (const t of b.pieces) {
        const found = betweenTwo(s, t);
        if (found.far < best.far) best = found;
      }
    return best;
  }
  const splitA = a.halves && (!b.halves || a.box.getSize(vector()).lengthSq() > b.box.getSize(vector()).lengthSq());
  const pairs = splitA ? a.halves.map(h => [h, b]) : b.halves.map(h => [a, h]);
  if (apart(pairs[1][0].box, pairs[1][1].box) < apart(pairs[0][0].box, pairs[0][1].box)) pairs.reverse();
  for (const [x, y] of pairs) best = search(x, y, best);
  return best;
}
const onTriangles = (shape, p) => search(treeOf(shape), treeOf(pointOf(p)), { far: Infinity });

// the place of the exact shape nearest to p: { at, rough }
export function nearest(shape, p) {
  switch (shape.kind) {
    case 'point':
      return { at: shape.at };
    case 'line':
      return { at: onPiece(...shape.points, p) };
    case 'circle': {
      const d = p.clone().sub(shape.center).projectOnPlane(shape.way);
      const at = d.length() < 1e-9 ? undefined : shape.center.clone().addScaledVector(d.normalize(), shape.radius);
      if (at && (shape.whole || onTriangles(shape, at).far < sagging(shape))) return { at };
      const rough = onTriangles(shape, p).a; // beside an arc that is one of its ends, and from its axis any place is as near
      return { at: rough.sub(shape.center).projectOnPlane(shape.way).setLength(shape.radius).add(shape.center) };
    }
    case 'curve':
      return { at: onTriangles(shape, p).a, rough: true };
  }
  const { far, a } = onTriangles(shape, p);
  let at;
  if (shape.kind === 'flat') {
    at = p.clone().addScaledVector(shape.normal, -p.clone().sub(shape.triangles[0][0]).dot(shape.normal));
    if (onTriangles(shape, at).far < 1e-6) return { at };
  } else if (shape.kind === 'cylinder') {
    const t = THREE.MathUtils.clamp(p.clone().sub(shape.center).dot(shape.way), -shape.height / 2, shape.height / 2),
      axis = shape.center.clone().addScaledVector(shape.way, t);
    let out = p.clone().sub(shape.center).projectOnPlane(shape.way);
    if (out.length() < 1e-6) out = a.clone().sub(shape.center).projectOnPlane(shape.way);
    at = axis.addScaledVector(out.normalize(), shape.radius);
    if (onTriangles(shape, at).far < sagging(shape)) return { at };
  } else if (shape.kind === 'sphere') {
    const out = p.clone().sub(shape.center);
    at = shape.center
      .clone()
      .addScaledVector((out.length() < 1e-6 ? a.clone().sub(shape.center) : out).normalize(), shape.radius);
    if (onTriangles(shape, at).far < sagging(shape)) return { at };
  } else return { at: a, rough: true };
  // past its rim, which is known exactly too
  const rim = shape.edges.map(e => nearest(e, p)).sort((x, y) => x.at.distanceTo(p) - y.at.distanceTo(p))[0];
  return rim && rim.at.distanceTo(p) < far + 0.1 ? rim : { at: a, rough: true };
}
// how far the triangles or straight pieces of something round can be from it
const sagging = shape => Math.min(0.06, shape.radius * 0.2);

// how near two shapes come: { far, a, b, rough }
export function gap(s, t) {
  const start = search(treeOf(s), treeOf(t), { far: Infinity });
  let a = { at: start.a },
    b = { at: start.b },
    far = Infinity;
  // from the nearest places of the triangles to those of the exact shapes, each the nearest to the other
  for (let i = 0; i < 200; i++) {
    [a, b] = [nearest(s, b.at), undefined];
    b = nearest(t, a.at);
    const now = a.at.distanceTo(b.at);
    if (Math.abs(far - now) < 1e-8) break;
    far = now;
  }
  return { far: a.at.distanceTo(b.at), a: a.at, b: b.at, rough: !!(a.rough || b.rough) };
}

// ---- how two of them are measured

const degrees = THREE.MathUtils.radToDeg;
const half = shape => shape.sweep >= Math.PI - 0.01; // less of a circle isn't measured from its middle: a rounded corner
// what it is when it goes on for ever: a point, a line or a plane
function carrier(shape) {
  switch (shape.kind) {
    case 'point':
      return { at: shape.at };
    case 'line':
      return { at: shape.points[0], way: shape.way, middle: shape.points[0].clone().lerp(shape.points[1], 0.5) };
    case 'flat':
      return { at: shape.middle, normal: shape.normal, middle: shape.middle };
    case 'circle':
    case 'sphere':
      return half(shape) ? { at: shape.center, round: true } : undefined;
    case 'cylinder':
      return half(shape) ? { at: shape.center, way: shape.way, middle: shape.center, round: true } : undefined;
  }
}
const parallel = angle => angle < 0.05;
function angleOf(a, b) {
  const [u, v] = [a, b].map(c => c?.way ?? c?.normal);
  if (!u || !v) return;
  const angle = degrees(Math.atan2(u.clone().cross(v).length(), Math.abs(u.dot(v))));
  return !a.way === !b.way ? angle : 90 - angle;
}
const onCarrier = (c, p) =>
  c.way
    ? footOnLine(p, c.at, c.way)
    : c.normal
      ? p.clone().addScaledVector(c.normal, -p.clone().sub(c.at).dot(c.normal))
      : c.at.clone();

// { says: 'distance' | 'centres' | 'centre' | 'nearest' | 'angle' | 'touching', value, a, b: the ends to draw, rough, near: how near they come
//   where that is another number, angle, same: true for one centre }
export function between(s, t) {
  const near = gap(s, t),
    [c, d] = [carrier(s), carrier(t)],
    angle = angleOf(c, d);
  const more = { angle: angle !== undefined && !parallel(angle) ? angle : undefined };
  if (c && d && (angle === undefined || parallel(angle))) {
    // a point or a centre stays where it is. Else from the middle of one straight across to the other, where that ends on it
    const fixed = c => !c.way && !c.normal;
    const forth = [c.middle ?? c.at, onCarrier(d, c.middle ?? c.at)],
      back = [onCarrier(c, d.middle ?? d.at), d.middle ?? d.at];
    const ends = fixed(c) ? [forth] : fixed(d) ? [back] : [forth, back];
    const onBoth = ([a, b]) =>
      [
        [s, c, a],
        [t, d, b],
      ].every(([shape, c, p]) => c.round || nearest(shape, p).at.distanceTo(p) < 0.01);
    let [a, b] = ends.find(onBoth) ?? ends[0];
    const value = a.distanceTo(b);
    if (!ends.some(onBoth) && Math.abs(value - near.far) < 1e-3) [a, b] = [near.a, near.b];
    const round = [c, d].filter(c => c.round).length;
    if (value > fits) {
      return {
        says: ['distance', 'centre', 'centres'][round],
        value,
        a,
        b,
        near: Math.abs(near.far - value) > fits ? near : undefined,
        ...more,
      };
    }
    if (round === 2) more.same = true;
  }
  const plain = shape => ['line', 'flat'].includes(shape.kind);
  if (more.angle && plain(s) && plain(t) && (near.far <= fits || (s.kind === 'flat' && t.kind === 'flat'))) {
    return { says: 'angle', value: angle, a: near.a, b: near.b, near: near.far > fits ? near : undefined };
  }
  return {
    says: near.far > fits ? 'nearest' : 'touching',
    value: near.far,
    a: near.a,
    b: near.b,
    rough: near.rough,
    ...more,
  };
}
