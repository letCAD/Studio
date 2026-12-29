// A flat face of the model in letCAD's words: its outline as a Circle, a Rectangle, a Slot or its lines and arcs, and the rule that takes
// it among the others. Plain geometry, without the page.

const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const unit = a => {
  const long = Math.hypot(...a) || 1;
  return a.map(v => v / long);
};
// what the mesh's rounding left goes, so 19.9998 is 20
const tidy = value => {
  const near = +value.toFixed(2);
  return (Math.abs(near - value) < 0.002 ? near : +value.toFixed(3)) || 0;
};

export const sides = {
  top: [0, 0, 1],
  bottom: [0, 0, -1],
  front: [0, -1, 0],
  back: [0, 1, 0],
  left: [-1, 0, 0],
  right: [1, 0, 0],
};

// right and up on a plane that faces that way, as letCAD's Plane has them
export function frame(n) {
  const up = Math.abs(n[2]) > 1 - 1e-9 ? [0, Math.sign(n[2]), 0] : unit([0, 0, 1].map((v, i) => v - n[i] * n[2]));
  return { u: cross(up, n), v: up };
}

// The lines round some triangles of a plane, the outer one first, in its u and v. p: nine numbers for each triangle
export function outlines(p, u, v) {
  const next = new Map(),
    edges = new Map(),
    points = new Map();
  for (let i = 0; i + 8 < p.length; i += 9) {
    const ids = [0, 3, 6].map(k => {
      const at = [p[i + k], p[i + k + 1], p[i + k + 2]],
        id = at.join();
      points.set(id, [dot(at, u), dot(at, v)]);
      return id;
    });
    ids.forEach((a, k) => edges.set(`${a} ${ids[(k + 1) % 3]}`, [a, ids[(k + 1) % 3]]));
  }
  for (const [a, b] of edges.values())
    if (!edges.has(`${b} ${a}`)) {
      if (next.has(a)) return; // two lines meet in a point
      next.set(a, b);
    }
  const loops = [];
  while (next.size) {
    const loop = [],
      first = next.keys().next().value;
    for (let at = first; ;) {
      const to = next.get(at);
      if (to === undefined) return; // it isn't closed
      loop.push(points.get(at));
      next.delete(at);
      if ((at = to) === first) break;
    }
    loops.push(straightened(loop));
  }
  const area = l =>
    l.reduce((sum, [x, y], i) => {
      const [a, b] = l[(i + 1) % l.length];
      return sum + (x * b - a * y) / 2;
    }, 0);
  return loops.filter(l => l.length > 2).sort((a, b) => Math.abs(area(b)) - Math.abs(area(a)));
}

// without the points on a straight side
function straightened(loop) {
  return loop.filter((b, i) => {
    const a = loop.at(i - 1),
      c = loop[(i + 1) % loop.length],
      long = Math.hypot(c[0] - a[0], c[1] - a[1]);
    return !long || Math.abs((c[0] - a[0]) * (b[1] - a[1]) - (c[1] - a[1]) * (b[0] - a[0])) / long > 5e-4;
  });
}

// what letCAD draws such a line with, undefined for a curve that is none of them
export function shapeOf(loop) {
  const [xs, ys] = [0, 1].map(i => loop.map(p => p[i])),
    low = [Math.min(...xs), Math.min(...ys)],
    high = [Math.max(...xs), Math.max(...ys)];
  const at = [0, 1].map(i => (low[i] + high[i]) / 2);
  if (loop.length >= 8) {
    // the circle through three of them
    const [a, b, c] = [0, 1, 2].map(k => loop[Math.floor((k * loop.length) / 3)]);
    const d = 2 * (a[0] * (b[1] - c[1]) + b[0] * (c[1] - a[1]) + c[0] * (a[1] - b[1])),
      q = p => p[0] ** 2 + p[1] ** 2;
    const x = (q(a) * (b[1] - c[1]) + q(b) * (c[1] - a[1]) + q(c) * (a[1] - b[1])) / d,
      y = (q(a) * (c[0] - b[0]) + q(b) * (a[0] - c[0]) + q(c) * (b[0] - a[0])) / d;
    const r = Math.hypot(a[0] - x, a[1] - y);
    const turned = loop.every((p, i) => {
      const o = loop[(i + 1) % loop.length];
      return Math.hypot(o[0] - p[0], o[1] - p[1]) < r;
    });
    if (turned && loop.every(p => Math.abs(Math.hypot(p[0] - x, p[1] - y) - r) < 0.003))
      return { kind: 'circle', x: tidy(x), y: tidy(y), width: tidy(2 * r) };
  }
  // its straight sides along x and y
  const size = [high[0] - low[0], high[1] - low[1]];
  const reach = i => {
    const on = loop.filter(p => high[1 - i] - p[1 - i] < 5e-4).map(p => p[i]);
    return Math.max(...on) - Math.min(...on);
  };
  const straight = [reach(0), reach(1)];
  // the round ends of a slot may have no point at their very end
  const long = [0, 1].find(i => straight[i] > 0.01 && !(straight[1 - i] > 0.01));
  if (long !== undefined) {
    const width = straight[long] + size[1 - long],
      end = straight[long] / 2,
      r = size[1 - long] / 2;
    const middle = [...at];
    const on = loop.filter(p => high[1 - long] - p[1 - long] < 5e-4).map(p => p[long]);
    middle[long] = (Math.max(...on) + Math.min(...on)) / 2;
    if (
      loop.length >= 8 &&
      loop.every(
        p =>
          Math.abs(
            Math.hypot(Math.max(Math.abs(p[long] - middle[long]) - end, 0), p[1 - long] - middle[1 - long]) - r,
          ) < 0.01,
      )
    ) {
      return {
        kind: 'slot',
        x: tidy(middle[0]),
        y: tidy(middle[1]),
        width: tidy(width),
        height: tidy(2 * r),
        upright: long === 1,
      };
    }
  } else if (straight[0] > 0.01) {
    const r = (size[0] - straight[0]) / 2,
      half = size.map(s => s / 2 - r);
    const off = p => {
      const [x, y] = [0, 1].map(i => Math.abs(p[i] - at[i]) - half[i]);
      return Math.hypot(Math.max(x, 0), Math.max(y, 0)) + Math.min(Math.max(x, y), 0) - r;
    };
    if ((r < 0.005 ? loop.length === 4 : loop.length >= 12) && loop.every(p => Math.abs(off(p)) < 0.01)) {
      return {
        kind: 'rectangle',
        x: tidy(at[0]),
        y: tidy(at[1]),
        width: tidy(size[0]),
        height: tidy(size[1]),
        ...(r < 0.005 ? {} : { radius: tidy(r) }),
      };
    }
  }
  return pathOf(loop);
}

// lines and arcs. A curve is meshed as short sides of one length that each turn as much: an arc. Other curves are none of them
function pathOf(loop) {
  const n = loop.length,
    side = i => {
      const a = loop[(i + n) % n],
        b = loop[(i + 1) % n];
      return [b[0] - a[0], b[1] - a[1]];
    };
  const long = Array.from({ length: n }, (_, i) => Math.hypot(...side(i)));
  // how much it turns at each point, to the left
  const turn = Array.from({ length: n }, (_, i) => {
    const u = side(i - 1),
      w = side(i);
    return Math.atan2(u[0] * w[1] - u[1] * w[0], u[0] * w[0] + u[1] * w[1]);
  });
  // whether the sides before and after a point are of one arc
  const bends = i => Math.abs(turn[i]) < 0.55 && Math.abs(long[(i - 1 + n) % n] - long[i]) < 0.002 + 0.01 * long[i];
  const same = (i, j) => bends(i) && bends(j) && Math.abs(turn[i] - turn[j]) < 0.01 + 0.03 * Math.abs(turn[i]);
  const first = turn.findIndex((_, i) => !bends(i));
  if (first < 0) return;
  const steps = [];
  for (let k = 0; k < n;) {
    let end = k + 1;
    const at = i => (first + i) % n;
    if (end < n && bends(at(end))) {
      end++;
      while (end < n && same(at(end - 1), at(end))) end++;
    }
    const [from, to] = [loop[at(k)], loop[at(end)]];
    if (end - k === 1) steps.push({ to });
    else {
      // the middle of the arc, on it and not on a side of its mesh: across the chord, by the angle it turns
      const angle = turn[at(k + 1)] * (end - k),
        high = Math.tan(angle / 4) / 2;
      steps.push({
        angle,
        through: [(from[0] + to[0]) / 2 + (to[1] - from[1]) * high, (from[1] + to[1]) / 2 - (to[0] - from[0]) * high],
        to,
      });
    }
    k = end;
  }
  if (steps.length > 24) return;
  // between two lines there is a corner, or it is a curve that was cut in pieces
  if (
    steps.some((s, i) => {
      const next = steps[(i + 1) % steps.length],
        at = loop.indexOf(s.to);
      return !s.through && !next.through && Math.abs(turn[at]) < 0.15;
    })
  )
    return;
  if (!steps.some(s => s.through)) return { kind: 'corners', points: loop.map(p => p.map(tidy)) };
  const rounded = roundedCorners(steps);
  if (rounded) return rounded;
  // a line comes last where there is one: letCAD draws that by itself
  const last = steps.findLastIndex(s => !s.through),
    order = [...steps.slice(last + 1), ...steps.slice(0, last + 1)];
  return {
    kind: 'path',
    points: [order.at(-1).to, ...order.flatMap(s => (s.through ? [s.through, s.to] : [s.to]))].map(p =>
      p.map(v => +v.toFixed(3) || 0),
    ),
    arcs: order.map(s => !!s.through),
  };
}

// straight sides whose arcs only round the corner between two of them: those corners, with the radius of each. Exact where the
// points of an arc are not
function roundedCorners(steps) {
  const points = [],
    radii = [],
    n = steps.length,
    from = i => steps[(i - 1 + n) % n].to;
  for (const [i, s] of steps.entries()) {
    const next = steps[(i + 1) % n];
    if (!s.through) {
      if (!next.through) {
        points.push(s.to);
        radii.push(0);
      }
      continue;
    }
    const before = steps[(i - 1 + n) % n],
      a = from(i - 1),
      b = from(i),
      c = s.to,
      d = next.to;
    if (before.through || next.through || Math.abs(s.angle) > 3) return;
    const u = unit([b[0] - a[0], b[1] - a[1]]),
      w = unit([d[0] - c[0], d[1] - c[1]]),
      sine = u[0] * w[1] - u[1] * w[0];
    if (Math.abs(Math.atan2(sine, u[0] * w[0] + u[1] * w[1]) - s.angle) > 0.02) return;
    const far = ((c[0] - b[0]) * w[1] - (c[1] - b[1]) * w[0]) / sine;
    points.push([b[0] + u[0] * far, b[1] + u[1] * far]);
    radii.push(tidy(Math.hypot(c[0] - b[0], c[1] - b[1]) / 2 / Math.abs(Math.sin(s.angle / 2))));
  }
  return { kind: 'corners', points: points.map(p => p.map(tidy)), radii };
}

const area = p => {
  let all = 0;
  for (let i = 0; i + 8 < p.length; i += 9)
    all +=
      Math.hypot(
        ...cross(
          [0, 1, 2].map(k => p[i + 3 + k] - p[i + k]),
          [0, 1, 2].map(k => p[i + 6 + k] - p[i + k]),
        ),
      ) / 2;
  return all;
};
// a round number between two
const between = (low, high) => {
  for (let digits = 1; ; digits++) {
    const n = Number(Math.sqrt(low * high).toPrecision(digits));
    if ((n > 1.05 * low && n < high / 1.05) || digits > 6) return n;
  }
};

// whether it needs more than hundredths
const rough = shape =>
  [shape.x, shape.y, shape.width, shape.height, ...(shape.points ?? []).flat()].some(
    v => Math.abs(v * 100 - Math.round(v * 100)) > 0.01,
  );

// One face of a part, in its code's own axes, as the server's PushPullEdit.Face without `by`, or a text that says why letCAD has no words for it.
// faces: the part's flat ones, [{ normal, positions, area }], the first is the one meant. box: { min, max } of the part
export function describe(faces, box) {
  const seen = faces.map(({ normal, positions }) => {
    const { u, v } = frame(normal),
      ends = [
        [Infinity, -Infinity],
        [Infinity, -Infinity],
      ];
    for (let i = 0; i < positions.length; i += 3) {
      const p = [positions[i], positions[i + 1], positions[i + 2]];
      [u, v].forEach((way, k) => {
        const d = dot(p, way);
        ends[k] = [Math.min(ends[k][0], d), Math.max(ends[k][1], d)];
      });
    }
    const middle = ends.map(([a, b]) => (a + b) / 2),
      far = dot([positions[0], positions[1], positions[2]], normal);
    return {
      normal,
      u,
      v,
      middle,
      far,
      center: [0, 1, 2].map(k => u[k] * middle[0] + v[k] * middle[1] + normal[k] * far),
    };
  });
  const [mine] = seen,
    { u, v, normal } = mine,
    loops = outlines(faces[0].positions, u, v);
  if (!loops?.length) return 'its outline touches itself';
  const side = Object.keys(sides).find(s => dot(sides[s], normal) > 1 - 1e-6);
  const corner = (way, most) =>
    [0, 1, 2].reduce((sum, k) => sum + way[k] * (way[k] > 0 === most ? box.max[k] : box.min[k]), 0);
  const drawn = from => loops.map(loop => shapeOf(loop.map(p => [p[0] - from[0], p[1] - from[1]])));
  const answer = (place, shapes) => ({
    ...place,
    shape: shapes[0],
    ...(shapes.length > 1 ? { openings: shapes.slice(1) } : {}),
  });
  const shapes = drawn(mine.middle);
  if (shapes.some(s => !s)) return 'its outline is too curved to write';
  // the furthest one is on that side of the part, whose middle its outline is measured from
  if (side && corner(normal, true) - mine.far < 0.002) {
    const there = drawn([u, v].map(way => (corner(way, true) + corner(way, false)) / 2));
    // where the part ends in a curve, its middle is only as exact as the mesh: the rule's is better then
    if (there.every(s => s && !rough(s)) || shapes.some(rough) || typeof rule() === 'string')
      return answer({ on: side }, there);
  }
  const place = rule();
  return typeof place === 'string' ? place : answer(place, shapes);

  // what takes it from all the faces of the part, or why nothing does
  function rule() {
    const same = seen.filter(f => dot(f.normal, normal) > 1 - 1e-6),
      slope = n => Math.abs(n[2]) > 1e-6 && Math.abs(n[2]) < 1 - 1e-6;
    const facing = side ? { facing: side } : { direction: normal.map(d => +d.toFixed(3) || 0) };
    if (!side && slope(normal) && seen.filter(f => slope(f.normal)).length === 1) return { sloped: true };
    if (same.length === 1) return facing;
    const at = Object.keys(sides).find(s =>
      same.every(f => f === mine || dot(f.center, sides[s]) < dot(mine.center, sides[s]) - 0.01),
    );
    if (at) return { ...facing, at };
    const areas = same.map(f => area(faces[seen.indexOf(f)].positions)).sort((a, b) => b - a),
      own = area(faces[0].positions);
    return own > 1.2 * areas[1]
      ? { ...facing, over: between(areas[1], own) }
      : 'letCAD has no rule that tells it from the others';
  }
}
