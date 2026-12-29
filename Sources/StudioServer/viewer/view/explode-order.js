// Where each part goes when a model is exploded and code2cad.json doesn't say: up, in the order they lift off each other, as far as
// it takes to clear the ones below. A cube comes out of its box, a lid off it, and the screws out of the lid. Parts that are only
// beside each other move away from the middle instead

const cells = 96; // along the longer side of where two parts are over each other: of the whole model, a standoff would get only a few

// parts: the corners of each one's triangles, as x, y, z after each other. Gives [x, y, z] in mm for each
export function apart(parts) {
  const boxes = parts.map(box),
    all = boxes.reduce((a, b) => ({
      min: a.min.map((v, i) => Math.min(v, b.min[i])),
      max: a.max.map((v, i) => Math.max(v, b.max[i])),
    }));
  const gap = Math.hypot(...all.max.map((v, i) => v - all.min[i])) * 0.08;

  // on[a]: the parts that a lifts off, before which they can't go up themselves
  const on = parts.map(() => []);
  for (let a = 0; a < parts.length; a++)
    for (let b = a + 1; b < parts.length; b++) {
      const from = [0, 1].map(i => Math.max(boxes[a].min[i], boxes[b].min[i])),
        size = [0, 1].map(i => Math.min(boxes[a].max[i], boxes[b].max[i]) - from[i]);
      if (!(Math.min(...size) > 0)) continue;
      const cell = Math.max(...size) / cells,
        [wide, deep] = size.map(s => Math.ceil(s / cell));
      const { both, aHeld, bHeld } = held(...[a, b].map(i => heights(parts[i], from, cell, wide, deep)));
      if (!both) continue;
      const middle = i => boxes[i].min[2] + boxes[i].max[2];
      // one inside a closed other is held both ways, and pressed or screwed ones overlap a little: the one held less goes
      const aUp = aHeld !== bHeld ? aHeld < bHeld : middle(a) >= middle(b);
      on[aUp ? a : b].push(aUp ? b : a);
    }

  const up = parts.map(() => undefined),
    left = new Set(parts.keys());
  while (left.size) {
    // parts that hold each other in a circle have no first one: then it's the one with the fewest under it, and the lowest of those
    const waits = i => on[i].filter(b => left.has(b)).length;
    const next = [...left].reduce((a, b) => ((waits(b) - waits(a) || boxes[b].min[2] - boxes[a].min[2]) < 0 ? b : a));
    left.delete(next);
    up[next] = Math.max(
      0,
      ...on[next].filter(b => up[b] !== undefined).map(b => up[b] + boxes[b].max[2] - boxes[next].min[2] + gap),
    );
  }
  if (up.some(Boolean)) return up.map(z => [0, 0, z]);
  const middle = b => [0, 1].map(i => (b.min[i] + b.max[i]) / 2),
    from = middle(all);
  return boxes.map(b => [...middle(b).map((v, i) => (v - from[i]) * 0.6), 0]);
}

function box(p) {
  const min = [Infinity, Infinity, Infinity],
    max = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < p.length; i++) {
    min[i % 3] = Math.min(min[i % 3], p[i]);
    max[i % 3] = Math.max(max[i % 3], p[i]);
  }
  return { min, max };
}

// the lowest and highest place of the part over each cell's middle, NaN beside it
function heights(p, from, cell, wide, deep) {
  const low = new Float32Array(wide * deep).fill(NaN),
    high = low.slice();
  const first = (v, i) => Math.max(Math.ceil((v - from[i]) / cell - 0.5), 0),
    last = (v, i, n) => Math.min(Math.floor((v - from[i]) / cell - 0.5), n - 1);
  for (let t = 0; t < p.length; t += 9) {
    const [ax, ay, az, bx, by, bz, cx, cy, cz] = p.subarray(t, t + 9),
      area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay);
    if (!area) continue;
    for (let y = first(Math.min(ay, by, cy), 1), y1 = last(Math.max(ay, by, cy), 1, deep); y <= y1; y++) {
      for (let x = first(Math.min(ax, bx, cx), 0), x1 = last(Math.max(ax, bx, cx), 0, wide); x <= x1; x++) {
        const px = from[0] + (x + 0.5) * cell,
          py = from[1] + (y + 0.5) * cell;
        const v = ((px - ax) * (cy - ay) - (cx - ax) * (py - ay)) / area,
          w = ((bx - ax) * (py - ay) - (px - ax) * (by - ay)) / area;
        if (v < 0 || w < 0 || v + w > 1) continue;
        const z = az + v * (bz - az) + w * (cz - az),
          i = y * wide + x;
        if (!(low[i] <= z)) low[i] = z;
        if (!(high[i] >= z)) high[i] = z;
      }
    }
  }
  return { low, high };
}

// over how many cells there is something of both, and where each would hit the other on its way up
function held(a, b) {
  let both = 0,
    aHeld = 0,
    bHeld = 0;
  for (let i = 0; i < a.low.length; i++) {
    if (Number.isNaN(a.low[i]) || Number.isNaN(b.low[i])) continue;
    both++;
    if (b.high[i] > a.low[i] + 0.01) aHeld++;
    if (a.high[i] > b.low[i] + 0.01) bHeld++;
  }
  return { both, aHeld, bHeld };
}
