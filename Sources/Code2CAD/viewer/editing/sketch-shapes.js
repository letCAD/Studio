// The shapes of a sketch drawn on a face, without the page: a rectangle and a circle by their middle and size, and a path of
// lines and arcs that closes. { kind: 'rectangle', x, y, width, height }, { kind: 'circle', x, y, width } and
// { kind: 'outline', points: [[x, y]], bulges: [0] }: the bulge of the side after each point is 0 for a line, and for an arc the
// tangent of a quarter of the angle it goes round, more than 0 to the left (counterclockwise), so it stays the same shape when its ends move

export const tidy = value => +value.toFixed(3) || 0;
const minus = (a, b) => [a[0] - b[0], a[1] - b[1]],
  cross = (a, b) => a[0] * b[1] - a[1] * b[0],
  dot = (a, b) => a[0] * b[0] + a[1] * b[1];
/** @type {(a: number[], b: number[]) => number} */
export const far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
const next = (shape, i) => (i + 1) % shape.points.length;

// ---- arcs

// the point halfway along it
export function through(a, b, bulge) {
  const [dx, dy] = minus(b, a);
  return [(a[0] + b[0]) / 2 + (dy * bulge) / 2, (a[1] + b[1]) / 2 - (dx * bulge) / 2];
}
// the bulge of the arc from a to b through m, 0 when they are in line
export function bulgeThrough(a, m, b) {
  const p = minus(a, m),
    q = minus(b, m),
    turn = cross(p, q),
    angle = Math.atan2(Math.abs(turn), dot(p, q));
  return Math.abs(turn) < 1e-9 ? 0 : -Math.sign(turn) * Math.tan((Math.PI - angle) / 2);
}
// of the arc that leaves a in that direction and ends at b
export function bulgeAlong(a, way, b) {
  const chord = minus(b, a),
    angle = Math.atan2(cross(way, chord), dot(way, chord));
  return Math.abs(angle) > Math.PI - 0.01 ? 0 : Math.tan(angle / 2);
}
export const radius = (a, b, bulge) => (far(a, b) * (1 + bulge * bulge)) / (4 * Math.abs(bulge));
// the bulge for a radius, on the same side and as much of the circle, or half a circle when that is too small to reach
export function bulgeFor(a, b, r, bulge) {
  const half = far(a, b) / 2,
    angle = Math.asin(Math.min(1, half / r)) / 2; // a quarter of what it goes round
  return Math.sign(bulge) * Math.tan(Math.abs(bulge) > 1 ? Math.PI / 2 - angle : angle);
}
// which way a side goes at its end, or at its start
export function heading(a, b, bulge, atStart = false) {
  const [dx, dy] = minus(b, a),
    turn = 2 * Math.atan(bulge) * (atStart ? -1 : 1),
    length = Math.hypot(dx, dy) || 1;
  return [(dx * Math.cos(turn) - dy * Math.sin(turn)) / length, (dx * Math.sin(turn) + dy * Math.cos(turn)) / length];
}
// a side as points, without its last
export function along(a, b, bulge) {
  if (!bulge) return [a];
  const m = through(a, b, bulge),
    r = radius(a, b, bulge),
    way = minus(m, [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]),
    length = Math.hypot(...way);
  const center = [m[0] - (way[0] / length) * r, m[1] - (way[1] / length) * r],
    turn = 4 * Math.atan(bulge);
  const from = Math.atan2(a[1] - center[1], a[0] - center[0]),
    count = Math.max(2, Math.ceil(Math.abs(turn) / (Math.PI / 24)));
  return Array.from({ length: count }, (_, i) =>
    i ? [center[0] + r * Math.cos(from + (turn * i) / count), center[1] + r * Math.sin(from + (turn * i) / count)] : a,
  );
}

// ---- shapes

// round it, as points
export function outline(shape) {
  const { kind, x, y, width: w, height: h } = shape;
  if (kind === 'circle')
    return Array.from({ length: 72 }, (_, i) => [
      x + (w / 2) * Math.cos((i * Math.PI) / 36),
      y + (w / 2) * Math.sin((i * Math.PI) / 36),
    ]);
  if (kind === 'rectangle')
    return [
      [x - w / 2, y - h / 2],
      [x + w / 2, y - h / 2],
      [x + w / 2, y + h / 2],
      [x - w / 2, y + h / 2],
    ];
  return shape.points.flatMap((p, i) => along(p, shape.points[next(shape, i)], shape.bulges[i]));
}
const area = points => points.reduce((sum, p, i) => sum + cross(p, points[(i + 1) % points.length]), 0) / 2;
export const size = shape => Math.abs(area(outline(shape)));

/** @param {number[]} at @param {number[][]} points */
export function inside([x, y], points) {
  let is = false;
  points.forEach(([ax, ay], i) => {
    const [bx, by] = points[(i + 1) % points.length];
    if (ay > y !== by > y && x < ((bx - ax) * (y - ay)) / (by - ay) + ax) is = !is;
  });
  return is;
}
export function distance(p, points) {
  return Math.min(
    ...points.map((a, i) => {
      const b = points[(i + 1) % points.length],
        way = minus(b, a),
        t = Math.max(0, Math.min(1, dot(minus(p, a), way) / (dot(way, way) || 1)));
      return far(p, [a[0] + way[0] * t, a[1] + way[1] * t]);
    }),
  );
}
// whether two pieces of line cross or touch
function meet(a, b, c, d) {
  const side = (p, q, r) => {
    const v = cross(minus(q, p), minus(r, p));
    return Math.abs(v) < 1e-9 ? 0 : Math.sign(v);
  };
  const on = (p, q, r) => side(p, q, r) === 0 && dot(minus(r, p), minus(r, q)) <= 1e-12;
  return (
    (side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0) ||
    on(a, b, c) ||
    on(a, b, d) ||
    on(c, d, a) ||
    on(c, d, b)
  );
}
const crossing = (p, q) => p.some((a, i) => q.some((c, j) => meet(a, p[(i + 1) % p.length], c, q[(j + 1) % q.length])));

// what is wrong with it, or nothing
export function problem(shape) {
  const points = outline(shape),
    n = points.length;
  if (!points.flat().every(Number.isFinite)) return 'That has no size';
  if (shape.kind === 'outline')
    for (let i = 0; i < n; i++)
      for (let j = i + 2; j < n; j++) {
        if ((j + 1) % n !== i && meet(points[i], points[i + 1], points[j], points[(j + 1) % n]))
          return 'Its sides cross each other';
      }
  if (Math.abs(area(points)) < 0.01) return 'That has no size';
}

// a shape that is all inside another is a hole in it, and one inside the hole stands by itself again: [{ shape, holes }]
export function nested(shapes) {
  const all = shapes.map(shape => ({ shape, points: outline(shape), size: size(shape) }));
  const around = one =>
    all.filter(
      o => o !== one && o.size > one.size && inside(one.points[0], o.points) && !crossing(one.points, o.points),
    );
  const deep = new Map(all.map(one => [one, around(one)]));
  const made = new Map(
    all.filter(one => deep.get(one).length % 2 === 0).map(one => [one, { shape: one.shape, holes: [] }]),
  );
  for (const one of all) {
    if (made.has(one)) continue;
    made.get(deep.get(one).reduce((a, b) => (b.size < a.size ? b : a)))?.holes.push(one.shape);
  }
  return [...made.values()];
}

// ---- its dimensions

// { key, value, at, away }: beside `at`, on the side that is not `away`
export function dimensions(shape) {
  const { kind, x, y, width: w, height: h } = shape;
  if (kind === 'circle')
    return [{ key: 'width', name: 'Diameter', sign: 'Ø', value: w, at: [x, y - w / 2], away: [x, y] }];
  if (kind === 'rectangle')
    return [
      { key: 'width', name: 'Width', value: w, at: [x, y - h / 2], away: [x, y] },
      { key: 'height', name: 'Height', value: h, at: [x + w / 2, y], away: [x, y] },
    ];
  const all = outline(shape);
  return shape.points.map((a, i) => {
    const b = shape.points[next(shape, i)],
      bulge = shape.bulges[i],
      middle = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
    if (bulge)
      return { key: i, name: 'Radius', sign: 'R', value: radius(a, b, bulge), at: through(a, b, bulge), away: middle };
    // on the outer side of the line
    const one = [middle[0] - (b[1] - a[1]) / 100, middle[1] + (b[0] - a[0]) / 100];
    return {
      key: i,
      name: 'Length',
      value: far(a, b),
      at: middle,
      away: inside(one, all) ? one : [2 * middle[0] - one[0], 2 * middle[1] - one[1]],
    };
  });
}

// The shape with one of them changed. A line gets longer at its end and takes the sides after it along, until one that goes
// back the same way makes up for it: so an L stays an L
export function resized(shape, key, value) {
  if (shape.kind !== 'outline') return { ...shape, [key]: value };
  const points = shape.points.map(p => [...p]),
    bulges = [...shape.bulges],
    n = points.length,
    a = points[key],
    b = points[(key + 1) % n];
  if (bulges[key]) {
    bulges[key] = bulgeFor(a, b, value, bulges[key]);
    return { ...shape, bulges };
  }
  const length = far(a, b),
    way = minus(b, a).map(d => d / length),
    by = way.map(d => d * (value - length)),
    moved = [];
  let ends = false;
  for (let i = (key + 1) % n; i !== key; i = (i + 1) % n) {
    moved.push(i);
    const side = minus(points[(i + 1) % n], points[i]);
    if (!bulges[i] && Math.abs(cross(way, side)) < 1e-6 * Math.hypot(...side) && dot(side, minus(side, by)) > 0) {
      ends = true;
      break;
    }
  }
  for (const i of ends ? moved : moved.slice(0, 1)) points[i] = points[i].map((d, k) => tidy(d + by[k]));
  return { ...shape, points };
}

export function moved(shape, dx, dy) {
  if (shape.kind !== 'outline') return { ...shape, x: tidy(shape.x + dx), y: tidy(shape.y + dy) };
  return { ...shape, points: shape.points.map(([x, y]) => [tidy(x + dx), tidy(y + dy)]) };
}
// where it is: its middle, or where an outline starts
export const place = shape => (shape.kind === 'outline' ? shape.points[0] : [shape.x, shape.y]);

// what can be dragged: the corners, and the side of a circle
export function handles(shape) {
  const { kind, x, y, width: w } = shape;
  return kind === 'circle' ? [[x + w / 2, y]] : kind === 'rectangle' ? outline(shape) : shape.points;
}
export function dragged(shape, i, to) {
  if (shape.kind === 'circle') return { ...shape, width: tidy(2 * far([shape.x, shape.y], to)) };
  if (shape.kind === 'rectangle') return rectangle(outline(shape)[(i + 2) % 4], to);
  return { ...shape, points: shape.points.map((p, k) => (k === i ? to.map(tidy) : p)) };
}
export const rectangle = (a, b) => ({
  kind: 'rectangle',
  x: tidy((a[0] + b[0]) / 2),
  y: tidy((a[1] + b[1]) / 2),
  width: tidy(Math.abs(a[0] - b[0])),
  height: tidy(Math.abs(a[1] - b[1])),
});

// as the server takes it (Code2CADCore's SketchEdit)
export function written({ shape, holes }) {
  const inner = holes.length ? { holes: holes.map(shape => written({ shape, holes: [] })) } : {};
  if (shape.kind !== 'outline') return { ...shape, ...inner };
  const segments = shape.points.map((a, i) => {
    const to = shape.points[next(shape, i)],
      bulge = shape.bulges[i];
    return bulge ? { to, through: through(a, to, bulge).map(tidy) } : { to };
  });
  return { kind: 'outline', x: shape.points[0][0], y: shape.points[0][1], segments, ...inner };
}
