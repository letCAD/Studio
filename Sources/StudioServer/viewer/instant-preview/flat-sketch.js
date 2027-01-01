// The 2D sketches of the model, `Outline { rules }`, drawn flat over the 3D view: each line and arc with its name and size,
// what the rules leave free, and the rules that disagree. LetCAD's DrawnSketch describes them, with the instant preview.
// A click on a flat step in the list of parts opens its sketch too. One without rules, a `Circle` or an outline with its corners
// rounded, is `plain`: the server gives its sides, see StudioCore's StepSketch

const element = (tag, props = {}, ...children) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children.filter(c => c !== undefined && c !== null && c !== false));
  return e;
};
const svg = (tag, attributes = {}, text) => {
  const e = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [k, v] of Object.entries(attributes)) e.setAttribute(k, v);
  if (text !== undefined) e.textContent = text;
  return e;
};
const digits = n => String(+n.toFixed(2)).replace('-', '−');

const isCircle = s => s.kind === 'circle';
const isStraight = s => !s.points && Math.abs(s.curvature * s.length) < 1e-6;

// a side as points from its start to its end, a straight one only those two
export function points(side) {
  if (side.points) return side.points; // a curve
  const turn = side.curvature * side.length,
    steps = isStraight(side) ? 1 : Math.min(Math.max(Math.ceil(Math.abs(turn) / (Math.PI / 36)), 8), 400);
  return Array.from({ length: steps + 1 }, (_, i) => {
    const at = (side.length * i) / steps,
      half = (side.curvature * at) / 2;
    const chord = Math.abs(half) < 1e-9 ? at : (at * Math.sin(half)) / half;
    return [
      side.start[0] + chord * Math.cos(side.heading + half),
      side.start[1] + chord * Math.sin(side.heading + half),
    ];
  });
}

const flipped = (list, mirror) => list.map(([x, y]) => (mirror === 'y' ? [-x, y] : [x, -y]));

export function bounds(sketch) {
  const all = sketch.sides.flatMap(points),
    every = sketch.mirror ? [...all, ...flipped(all, sketch.mirror)] : all;
  const xs = every.map(p => p[0]),
    ys = every.map(p => p[1]);
  return { x: Math.min(...xs), y: Math.min(...ys), right: Math.max(...xs), top: Math.max(...ys) };
}

// a side that only moves along with a free one isn't free itself
const isFree = side => side.free.some(what => what !== 'start');

export function summary(sketch) {
  if (sketch.plain) return { state: 'plain', text: sketch.says };
  if (!sketch.solved) return { state: 'broken', text: 'Can’t be made' };
  if (sketch.ways) return { state: 'free', text: `Needs ${sketch.ways} more rule${sketch.ways === 1 ? '' : 's'}` };
  if (sketch.rules.some(r => r.state === 'twice')) return { state: 'twice', text: 'Has a rule too many' };
  return { state: 'decided', text: 'Fully decided' };
}

const size = side =>
  isStraight(side) || side.points
    ? digits(side.length)
    : isCircle(side)
      ? `⌀${digits(2 / Math.abs(side.curvature))}`
      : `R${digits(1 / Math.abs(side.curvature))}`;

// ---- the symbols of the rules, as other CAD programs draw them

const glyphs = {
  // in a square of 12
  horizontal: 'M2 6H10',
  vertical: 'M6 2V10',
  parallel: 'M2.5 10L5.5 2M6.5 10L9.5 2',
  perpendicular: 'M2 10H10M6 10V2.5',
  tangent: 'M1.5 10H10.5M6 10a3.5 3.5 0 1 1 .01 0',
  equal: 'M2.5 4.3H9.5M2.5 7.7H9.5',
  fixed: 'M6 2L2.8 7.5H9.2ZM1.5 10H10.5',
  // fixed one way and free the other: on wheels
  fixedY: 'M6 1.8L2.8 6.6H9.2ZM4.2 10.4a1.1 1.1 0 1 1 .01 0M7.8 10.4a1.1 1.1 0 1 1 .01 0',
  fixedX: 'M10.2 6L5.4 2.8V9.2ZM2.7 5.3a1.1 1.1 0 1 1 .01 0M2.7 8.9a1.1 1.1 0 1 1 .01 0',
  angle: 'M10.5 10H1.5L8 2.5M6.8 10A5.3 5.3 0 0 0 5 6',
};

// What a rule says, from LetCAD's label for it: { kind, sides }, the sides in the order it names them, with `where` for a point
// (start, end or center) fixed, or only its x or its y, and `degrees` for an angle: from +x for one side, how far the first turns from the second for two. Nothing for one without a symbol
export function symbol(rule, sides) {
  const says = (i, words) => rule.label === `${sides[i]?.name} ${words}`;
  const [a, b] = rule.sides;
  if (rule.sides.length === 1) {
    if (says(a, 'horizontal') || says(a, 'vertical'))
      return { kind: rule.label.endsWith('horizontal') ? 'horizontal' : 'vertical', sides: [a] };
    const start = `${sides[a]?.name} heading = `,
      degrees = rule.label.startsWith(start) ? Number(rule.label.slice(start.length)) : NaN;
    if (isStraight(sides[a]) && !isNaN(degrees))
      return degrees % 90 === 0
        ? { kind: degrees % 180 === 0 ? 'horizontal' : 'vertical', sides: [a] }
        : { kind: 'angle', sides: [a], degrees };
    for (const where of ['start', 'end', 'center'])
      for (const [way, kind] of [
        ['', 'fixed'],
        [' x', 'fixedX'],
        [' y', 'fixedY'],
      ]) {
        const point = `${sides[a]?.name} ${where}${way}`,
          other = rule.label.startsWith(`${point} = `)
            ? rule.label.slice(point.length + 3)
            : rule.label.endsWith(` = ${point}`)
              ? rule.label.slice(0, -point.length - 3)
              : '';
        if ((way ? /^-?[\d.]+$/ : /^\(-?[\d.]+, -?[\d.]+\)$/).test(other)) return { kind, sides: [a], where };
      }
    return;
  }
  if (rule.sides.length !== 2) return;
  for (const [i, j] of [
    [a, b],
    [b, a],
  ]) {
    const other = sides[j]?.name;
    for (const [kind, words] of [
      ['parallel', `parallel to ${other}`],
      ['perpendicular', `perpendicular to ${other}`],
      ['tangent', `tangent to ${other}`],
      ['equal', `length = ${other} length`],
      ['equal', `radius = ${other} radius`],
      ['equal', `radius = -${other} radius`],
    ])
      if (says(i, words)) return { kind, sides: [i, j] };
    const turn = `${sides[i]?.name} heading = ${other} heading `,
      by = rule.label.startsWith(turn) ? /^([+-]) ([\d.]+)$/.exec(rule.label.slice(turn.length)) : null;
    if (by && isStraight(sides[i]) && isStraight(sides[j]))
      return { kind: 'angle', sides: [i, j], degrees: Number(by[1] + by[2]) };
  }
}

// the side drawn after this one; the last of a mirrored half ends on the axis
const after = (sketch, i) => {
  if (!sketch.plain) return i + 1 < sketch.sides.length ? i + 1 : sketch.mirror ? undefined : 0;
  const { loop } = sketch.sides[i];
  return sketch.sides[i + 1]?.loop === loop ? i + 1 : sketch.sides.findIndex(s => s.loop === loop);
};

// The corners at 90° between two lines, as [side, the next one]: by a rule, or because the rules decide both directions
export function rightAngles(sketch) {
  const { sides } = sketch,
    asked = sketch.rules
      .map(r => symbol(r, sides))
      .filter(s => s?.kind === 'perpendicular')
      .map(s => s.sides);
  return sides
    .map((_, i) => [i, after(sketch, i)])
    .filter(([i, j]) => {
      if (j === undefined || i === j || !isStraight(sides[i]) || !isStraight(sides[j])) return false;
      if (Math.abs(Math.cos(sides[j].heading - sides[i].heading)) > 1e-5) return false;
      return (
        asked.some(pair => pair.includes(i) && pair.includes(j)) ||
        ![i, j].some(k => sides[k].free.includes('direction'))
      );
    });
}

// ---- what the code has for the sketch, from the server: LetCAD only gets the numbers

// The names behind the sizes, `depth` in `base.length == depth`. read: { sides, rules }, see StudioCore's OutlineAnswer.
// As { sides, rules }: for each side what its size is in the code, and the text of each rule that has a name in it
export function names(sketch, read) {
  const sides = sketch.sides.map((side, i) => {
    const straight = isStraight(side),
      is = `${side.name} ${straight ? 'length' : 'radius'} = `,
      now = straight ? side.length : 1 / Math.abs(side.curvature);
    // only while the rule holds: a side that has another size isn't named after it
    const rule = sketch.rules.findIndex(
      (r, n) =>
        read.rules[n] &&
        r.sides.includes(i) &&
        r.label.startsWith(is) &&
        Math.abs(Math.abs(Number(r.label.slice(is.length))) - now) < 2e-3,
    );
    return rule >= 0 ? read.rules[rule] : straight ? undefined : read.sides[i]?.radius;
  });
  return { sides, rules: read.rules.map(r => r?.pieces.map(p => p.text).join('') || undefined) };
}

// the pieces of an expression, cut short after `most` letters
function short(pieces, most) {
  const out = [];
  for (const p of pieces) {
    if (p.text.length > most) return [...out, { text: `${p.text.slice(0, most)}…` }];
    out.push(p);
    most -= p.text.length;
  }
  return out;
}

// what the picked sides are called in the code, or will be; nothing when one can't have a name
function calledAs(sides) {
  const called = [];
  for (const side of sides) called.push(side?.called ?? side?.free.find(name => !called.includes(name)));
  return called.every(Boolean) ? called : undefined;
}

// ---- a rule added by picking one side or two

// The rules that can be asked of the picked sides, as { kind, title, code, there }: there when the sketch has it already.
// called: what each picked side is called in the code
export function choices(sketch, picked, called) {
  const { sides } = sketch,
    [i, j] = picked,
    [a, b] = picked.map(p => sides[p]),
    [x, y] = called,
    round = side => side.kind === 'arc';
  const said = sketch.rules.map(r => symbol(r, sides)).filter(Boolean);
  const has = kind =>
    said.some(s => s.kind === kind && s.sides.length === picked.length && picked.every(p => s.sides.includes(p)));
  const rule = (kind, title, code) => ({ kind, title, code, there: has(kind) });
  if (picked.length === 1) {
    /** @type {{ kind?: string, title: string, code: string, there: boolean }[]} */
    const out = round(a)
      ? []
      : [rule('horizontal', 'Horizontal', `${x}.horizontal`), rule('vertical', 'Vertical', `${x}.vertical`)];
    const now = n => String(+n.toFixed(2));
    // what it has now, to change after
    if (!round(a) && a.free.includes('direction'))
      out.push({
        title: 'Set angle',
        code: `${x}.heading == ${now((Math.atan2(Math.sin(a.heading), Math.cos(a.heading)) * 180) / Math.PI)}`,
        there: false,
      });
    if (i === 0 && a.free.includes('start'))
      out.push({ ...rule('fixed', 'Fix its start', `${x}.start == [${a.start.map(now).join(', ')}]`), there: false });
    if (round(a) ? a.free.includes('radius') && !isStraight(a) : a.free.includes('length')) {
      out.push({
        title: round(a) ? 'Set radius' : 'Set length',
        code: round(a) ? `${x}.radius == ${now(1 / a.curvature)}` : `${x}.length == ${now(a.length)}`,
        there: false,
      });
    }
    return out;
  }
  const out = [];
  if (!round(a) && !round(b)) {
    out.push(
      rule('parallel', 'Parallel', `${y}.parallel(to: ${x})`),
      rule('perpendicular', 'Perpendicular', `${y}.perpendicular(to: ${x})`),
      rule('equal', 'Equal length', `${y}.length == ${x}.length`),
    );
  }
  // a radius is negative where an arc turns right
  if (round(a) && round(b))
    out.push(rule('equal', 'Equal radius', `${y}.radius == ${a.curvature * b.curvature < 0 ? '-' : ''}${x}.radius`));
  if ((round(a) || round(b)) && (after(sketch, i) === j || after(sketch, j) === i))
    out.push(rule('tangent', 'Tangent', `${y}.tangent(to: ${x})`));
  return out;
}

const icon = kind => {
  const e = svg('svg', { viewBox: '0 0 12 12', class: 'glyph', 'aria-hidden': true });
  if (kind) e.append(svg('path', { d: glyphs[kind] }));
  return e;
};

// ctx: { ask(), version() of the code, read(sketch) which answers with { read } or { problem }, look(file, line), add(code, sides, names) which
// answers with what went wrong, number(edit) writes one and tells whether it did, text(file) as it is saved, edit({ size, piece, value, over, anchor(), hold(on) }) }
export function drawnSketches(ctx) {
  const panel = document.querySelector('#drawn'),
    button = document.querySelector('#toggle-drawn'),
    picture = panel.querySelector('svg');
  const list = panel.querySelector('.drawn-list'),
    choice = panel.querySelector('select'),
    state = panel.querySelector('.drawn-state'),
    late = panel.querySelector('.drawn-late');
  let sketches = [],
    chosen = 0,
    open = false;
  let ruled = [], // those of the model that have rules
    shapes = [], // the flat shapes in its code, { step, rules }, see shapes in code/steps.js
    menu = [], // { label, go } for each in the menu
    source; // { step, place, isRuled } while the sketch of a step without them is shown
  let asking = false,
    again = false;
  let view; // what of the sketch's plane is seen: { x, y, scale }, its middle and the pixels to a millimetre
  let named = { sides: [], rules: [] }; // the names behind the sizes of the chosen one
  let read, readOf, unread; // what the code has for it, what that was asked for, and why there is none
  let reading = Promise.resolve();
  let held; // the side whose size is being typed, over its label
  let picked = []; // the sides clicked, one or two, for a rule to add
  let refused; // why one wasn't added, { text, version }: said until the code is another
  const offer = panel.querySelector('.drawn-offer');
  let lit = new Set(),
    litRule; // the sides pointed at, and the rule when it is one
  let corner, litCorner; // the point of the code whose numbers are open, and the one pointed at, from 0

  const label = (s, i) => {
    const at = s.sides[0],
      name = at ? `${at.file.replace('.swift', '')}, line ${at.line}` : `Sketch ${i + 1}`;
    if (s.plain) return `${name}: ${s.title}${sketches.length > 1 ? ` (${i + 1} of ${sketches.length})` : ''}`;
    const same = ruled.filter(o => o.sides[0]?.file === at?.file && o.sides[0]?.line === at?.line);
    return same.length > 1 && at ? `${name} (${same.indexOf(s) + 1} of ${same.length})` : name;
  };

  // beside: the list of parts stays in sight, as a step in it was clicked
  function toggle(on = !open, beside = false) {
    open = on;
    document.querySelector('main').classList.toggle('sketch-beside', open && beside);
    if (!open) corner = litCorner = undefined;
    if (!open && source) {
      [source, sketches, chosen, picked] = [undefined, ruled, 0, []];
      late.hidden = true;
    }
    button.hidden = !open && !ruled.length && !shapes.length;
    panel.hidden = !open;
    button.setAttribute('aria-pressed', open);
    button.querySelector('span').textContent = open ? '3D model' : 'Sketch';
    button.title = open ? 'Back to the model' : 'See the model’s 2D sketches';
    view = undefined;
    if (open) {
      panel.style.setProperty('--under', `${covered()}px`);
      draw();
      ctx.ask();
    }
  }

  // how much of the picture the list of parts covers, when it stays in sight
  const covered = () =>
    document.querySelector('main').classList.contains('sketch-beside')
      ? Math.max(
          0,
          document.querySelector('#left').getBoundingClientRect().right - picture.getBoundingClientRect().left,
        )
      : 0;

  // it stays still while a slider moves, and is fitted again only when the sketch leaves it or gets small in it
  function place(sketch, full, height) {
    const under = covered(),
      width = full - under; // the middle of what is free
    const b = bounds(sketch),
      w = Math.max(b.right - b.x, 1e-3),
      h = Math.max(b.top - b.y, 1e-3);
    const beside = sketch.plain ? 56 : Math.min(named.sides.some(Boolean) ? 140 : 100, width / (under ? 3.4 : 5)),
      above = 48,
      below = 92; // room for the names, and for the rules to add at the foot
    const fits = Math.min(Math.max(width - 2 * beside, 40) / w, Math.max(height - above - below, 40) / h);
    if (view) {
      const { x, y, scale } = view,
        halfW = (width - beside) / 2 / scale,
        halfH = (height - above) / 2 / scale,
        middle = x + under / 2 / scale;
      if (
        b.x >= middle - halfW &&
        b.right <= middle + halfW &&
        b.y >= y - halfH &&
        b.top <= y + halfH &&
        scale > fits * 0.45
      )
        return;
    }
    view = {
      x: (b.x + b.right) / 2 - under / 2 / fits,
      y: (b.y + b.top) / 2 - (below - above) / 2 / fits,
      scale: fits,
    };
  }

  function grid(width, height, at) {
    const g = svg('g', { class: 'grid' });
    const rough = 28 / view.scale,
      ten = 10 ** Math.floor(Math.log10(rough)),
      step = [1, 2, 5, 10].map(n => n * ten).find(n => n >= rough);
    const halfW = width / 2 / view.scale,
      halfH = height / 2 / view.scale;
    for (let i = Math.ceil((view.x - halfW) / step); i * step <= view.x + halfW; i++) {
      const x = at([i * step, 0])[0];
      g.append(svg('line', { x1: x, x2: x, y1: 0, y2: height, class: i === 0 ? 'axis' : '' }));
    }
    for (let i = Math.ceil((view.y - halfH) / step); i * step <= view.y + halfH; i++) {
      const y = at([0, i * step])[1];
      g.append(svg('line', { x1: 0, x2: width, y1: y, y2: y, class: i === 0 ? 'axis' : '' }));
    }
    g.append(svg('text', { x: width - 12, y: 20, 'text-anchor': 'end' }, `grid ${digits(step)} mm`));
    return g;
  }

  const stateOf = (sketch, i) => {
    const rules = sketch.rules.filter(r => r.sides.includes(i));
    return rules.some(r => r.state === 'broken') ? 'broken' : isFree(sketch.sides[i]) ? 'free' : '';
  };

  function drawPicture() {
    const sketch = sketches[chosen],
      { width, height } = picture.getBoundingClientRect();
    picture.replaceChildren();
    if (!sketch?.sides.length || !width || !height) return;
    picture.setAttribute('viewBox', `0 0 ${width} ${height}`);
    place(sketch, width, height);
    const at = ([x, y]) => [width / 2 + (x - view.x) * view.scale, height / 2 - (y - view.y) * view.scale];
    const path = list =>
      list
        .map(
          (p, i) =>
            `${i ? 'L' : 'M'}${at(p)
              .map(n => n.toFixed(2))
              .join(' ')}`,
        )
        .join('');
    const sides = sketch.sides.map(points),
      all = sides.flat();
    const half =
      sketch.mirror &&
      sides
        .map(s => flipped(s, sketch.mirror))
        .reverse()
        .map(s => [...s].reverse());
    const outline = half ? [...all, ...half.flat()] : all;
    picture.append(grid(width, height, at));
    const loops = sketch.plain
      ? [...new Set(sketch.sides.map(s => s.loop))].map(n => sides.filter((_, i) => sketch.sides[i].loop === n).flat())
      : [outline];
    if (sketch.solved)
      picture.append(
        svg('path', { d: loops.map(l => path(l) + 'Z').join(''), class: 'inside', 'fill-rule': 'evenodd' }),
      );
    if (half) picture.append(svg('path', { d: half.map(path).join(''), class: 'mirrored' }));
    // names go on the outside: on the right of a side when the outline goes round counterclockwise
    const area = sketch.plain
      ? 1
      : outline.reduce((sum, [x, y], i) => {
          const [u, v] = outline[(i + 1) % outline.length];
          return sum + x * v - u * y;
        }, 0);
    const texts = [];
    sketch.sides.forEach((side, i) => {
      const line = sides[i],
        g = svg('g', {
          class: `side ${stateOf(sketch, i)}${lit.has(i) ? ' lit' : ''}${picked.includes(i) ? ' picked' : ''}`,
          'data-side': i,
        });
      g.append(svg('path', { d: path(line), class: 'reach' }), svg('path', { d: path(line), class: 'stroke' }));
      picture.append(g);
      if (held === i) return;
      const [px, py] = at(line[0]),
        [qx, qy] = at(line.at(-1));
      if (Math.hypot(qx - px, qy - py) < 16 && !lit.has(i) && isStraight(side)) return;
      const heading = side.heading + (side.curvature * side.length) / 2,
        out = ((area < 0 ? 1 : -1) * Math.PI) / 2 + heading;
      const middle = isStraight(side)
        ? [(line[0][0] + line[1][0]) / 2, (line[0][1] + line[1][1]) / 2]
        : line[Math.floor(line.length / 2)];
      const [x, y] = at(middle),
        across = Math.cos(out),
        up = Math.sin(out);
      const text = svg('text', {
        x: x + across * 10,
        y: y - up * 14 + 4,
        'text-anchor': across > 0.35 ? 'start' : across < -0.35 ? 'end' : 'middle',
        class: `${stateOf(sketch, i)}${lit.has(i) ? ' lit' : ''}`,
      });
      text.append(
        ...(sketch.plain ? [] : [svg('tspan', {}, `${side.name} `)]),
        ...(named.sides[i]?.pieces.length
          ? [
              ...short(named.sides[i].pieces, 25).map(p =>
                svg('tspan', { class: 'var', ...(p.name && { 'data-edit': `${i}.${p.name}` }) }, p.text),
              ),
              svg('tspan', { class: 'size var-is' }, ' = '),
            ]
          : []),
        svg('tspan', { class: 'size', ...(editOf(i) !== undefined && { 'data-edit': editOf(i) }) }, size(side)),
      );
      texts.push({
        text,
        needed: lit.has(i),
        long: isCircle(side) ? (2 * view.scale) / Math.abs(side.curvature) : Math.hypot(qx - px, qy - py),
      });
    });
    for (const p of sides
      .filter((_, i) => !isCircle(sketch.sides[i]))
      .map(s => s[0])
      .concat(sketch.mirror ? [sides.at(-1).at(-1)] : [])) {
      const [cx, cy] = at(p);
      picture.append(svg('circle', { cx, cy, r: 3 }));
    }
    (sketch.points ?? []).forEach((p, n) => {
      if (!p.at) return;
      const [cx, cy] = at(p.at),
        isLit = n === corner || n === litCorner,
        g = svg('g', { class: `point${isPlain(p) ? ' plain' : ''}${isLit ? ' lit' : ''}`, 'data-point': n });
      g.append(
        svg('title', {}, `Point ${n + 1}`),
        svg('circle', { cx, cy, r: 9, class: 'around' }),
        svg('circle', { cx, cy, r: isLit ? 6 : 4.5 }),
      );
      picture.append(g);
    });
    const inward = (side, along) => side.heading + side.curvature * along + ((area < 0 ? -1 : 1) * Math.PI) / 2;
    const { corners, badges } = symbols(sketch, sides, at, inward);
    picture.append(...corners);
    // where names would cover each other the longer side's is kept; pointing at a side shows its own
    const kept = corners.flatMap(c => [...c.querySelectorAll('text')].map(t => t.getBBox())),
      meet = (t, k) => t.x < k.x + k.width && k.x < t.x + t.width && t.y < k.y + k.height && k.y < t.y + t.height;
    for (const { text } of texts.sort((a, b) => b.needed - a.needed || b.long - a.long)) {
      picture.append(text);
      let t = text.getBBox();
      const covers = () => kept.some(k => meet(t, k));
      if (covers() || t.x < 0 || t.x + t.width > width) {
        // the number alone may fit
        for (const e of text.querySelectorAll('.var, .var-is')) e.remove();
        t = text.getBBox();
      }
      if (covers()) text.remove();
      else kept.push(t);
    }
    // each symbol where there is room for it, off the lines if it can be; pointing at its rule or side shows one that has none
    kept.push(...corners.filter(c => !c.classList.contains('angle')).map(c => c.getBBox())); // an angle's number is kept already, and there is room in its arc
    const dots = sides.flatMap(line =>
      line.slice(1).flatMap((p, i) => {
        const [a, b] = [at(line[i]), at(p)],
          n = Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 6);
        return Array.from({ length: n + 1 }, (_, k) => ({
          x: a[0] + ((b[0] - a[0]) * k) / Math.max(n, 1),
          y: a[1] + ((b[1] - a[1]) * k) / Math.max(n, 1),
          width: 0,
          height: 0,
        }));
      }),
    );
    for (const { places, rules, needed } of badges.sort((a, b) => b.needed - a.needed)) {
      const w = rules.length * 17,
        boxes = places.map(place => {
          const [x, y] = place(w);
          return { x: x - w / 2, y: y - 8.5, width: w, height: 17 };
        });
      const free = boxes.filter(
        t => t.x > 0 && t.y > 0 && t.x + w < width && t.y + 17 < height && !kept.some(k => meet(t, k)),
      );
      const t = free.find(t => !dots.some(d => meet(t, d))) ?? free[0] ?? (needed ? boxes[0] : undefined);
      if (!t) continue;
      kept.push(t);
      rules.forEach(({ rule, kind }, n) => {
        const g = svg('g', {
          class: `badge ${ruleClass(sketch, rule)}`,
          'data-rule': rule,
          'data-look': rule,
          transform: `translate(${(t.x + n * 17 + 0.5).toFixed(1)} ${(t.y + 0.5).toFixed(1)})`,
        });
        g.append(
          svg('title', {}, sketch.rules[rule].label),
          svg('rect', { width: 16, height: 16, rx: 4 }),
          svg('path', { d: glyphs[kind], transform: 'translate(2 2)' }),
        );
        picture.append(g);
      });
    }
  }

  const ruleClass = (sketch, i) => {
    const { state, sides } = sketch.rules[i];
    return `${state}${litRule === i || (litRule === undefined && sides.some(s => lit.has(s))) ? ' lit' : ''}`;
  };

  // A square in each right corner, and the other rules as badges: beside the middle of their sides, or where two sides touch
  function symbols(sketch, sides, at, inward) {
    // the middle of a badge this wide, beside the side at a share of its length, and further off it by some pixels
    const near =
      (side, share, inside = 1, further = 0) =>
      width => {
        const along = side.length * share,
          line = points({ ...side, length: along }),
          [x, y] = at(line.at(-1)),
          a = inward(side, along);
        const off = (6 + (Math.abs(Math.cos(a)) * width) / 2 + Math.abs(Math.sin(a)) * 8.5 + further) * inside;
        return [x + Math.cos(a) * off, y - Math.sin(a) * off];
      };
    const around = (side, shares) =>
      [
        [1, 0],
        [-1, 0],
        [-1, 18],
        [-1, 36],
        [1, 18],
      ].flatMap(([inside, further]) => shares.map(share => near(side, share, inside, further)));
    const long = i => {
      const [a, b] = [at(sides[i][0]), at(sides[i].at(-1))];
      return Math.hypot(b[0] - a[0], b[1] - a[1]);
    };
    const right = rightAngles(sketch),
      said = sketch.rules.map((r, rule) => ({ ...symbol(r, sketch.sides), rule })).filter(s => s.kind);
    const corners = [],
      badges = [],
      beside = sides.map(() => []);
    for (const [i, j] of right) {
      const rule = said.find(s => s.kind === 'perpendicular' && s.sides.includes(i) && s.sides.includes(j))?.rule;
      const size = Math.min(11, long(i) / 2.5, long(j) / 2.5);
      if (size < 4) continue;
      const [x, y] = at(sides[j][0]),
        [a, b] = [sketch.sides[i].heading, sketch.sides[j].heading];
      const back = [-Math.cos(a) * size, Math.sin(a) * size],
        on = [Math.cos(b) * size, -Math.sin(b) * size];
      const state =
        rule !== undefined
          ? ruleClass(sketch, rule)
          : litRule === undefined && lit.has(i) && lit.has(j)
            ? 'holds lit'
            : 'holds';
      // an angle no rule asks for shows the last rule that gives one of the two its direction
      const from =
        rule ??
        said.findLast(
          s =>
            ['horizontal', 'vertical', 'parallel', 'perpendicular', 'angle'].includes(s.kind) &&
            (s.sides.includes(i) || s.sides.includes(j)),
        )?.rule;
      const g = svg('g', {
        class: `corner ${state}`,
        ...(rule !== undefined && { 'data-rule': rule }),
        ...(from !== undefined && { 'data-look': from }),
      });
      g.append(
        svg(
          'title',
          {},
          rule !== undefined ? sketch.rules[rule].label : `${sketch.sides[i].name} and ${sketch.sides[j].name} at 90°`,
        ),
        svg('path', { d: `M${x + back[0]} ${y + back[1]}l${on[0]} ${on[1]}L${x + on[0]} ${y + on[1]}` }),
      );
      corners.push(g);
    }
    for (const s of said) {
      const [i, j] = s.sides,
        lights = ruleClass(sketch, s.rule);
      if (s.kind.startsWith('fixed')) {
        const side = sketch.sides[i],
          k = side.curvature,
          middle = s.where === 'center';
        if (middle && isStraight(side)) continue;
        const p = middle
            ? [side.start[0] - Math.sin(side.heading) / k, side.start[1] + Math.cos(side.heading) / k]
            : s.where === 'start'
              ? sides[i][0]
              : sides[i].at(-1),
          [x, y] = at(p);
        if (middle) corners.push(svg('path', { d: `M${x - 5} ${y}h10M${x} ${y - 5}v10`, class: `centre ${lights}` }));
        const off = [
          [-1, 1],
          [1, 1],
          [-1, -1],
          [1, -1],
          [0, 1],
          [0, -1],
          [-1, 0],
          [1, 0],
        ];
        badges.push({
          places: [0, 14].flatMap(far => off.map(([dx, dy]) => w => [x + dx * (w / 2 + 6 + far), y + dy * (15 + far)])),
          rules: [s],
          needed: lights.endsWith('lit'),
        });
        continue;
      }
      if (s.kind === 'angle') {
        // drawn where the side starts, from +x; or in the corner of the two when they touch
        const touch =
          j !== undefined && (after(sketch, j) === i ? [j, i] : after(sketch, i) === j ? [i, j] : undefined);
        if (j === undefined || touch) {
          const second = touch ? touch[1] : i,
            radius = Math.min(26, long(second) / 2, touch ? long(touch[0]) / 2 : Infinity);
          if (radius >= 10) {
            let from = 0,
              turn = ((s.degrees % 360) * Math.PI) / 180;
            if (touch) {
              // from the end of the first back along it, the short way round to the second
              from = sketch.sides[touch[0]].heading + Math.PI;
              turn = Math.atan2(
                Math.sin(sketch.sides[second].heading - from),
                Math.cos(sketch.sides[second].heading - from),
              );
            }
            const [x, y] = at(sides[second][0]),
              on = (a, r) => `${(x + Math.cos(a) * r).toFixed(1)} ${(y - Math.sin(a) * r).toFixed(1)}`,
              middle = from + turn / 2,
              across = Math.cos(middle);
            const g = svg('g', { class: `angle ${lights}`, 'data-rule': s.rule, 'data-look': s.rule });
            g.append(
              svg('title', {}, sketch.rules[s.rule].label),
              svg('path', {
                d: `M${on(from, radius)}A${radius} ${radius} 0 ${Math.abs(turn) > Math.PI ? 1 : 0} ${turn > 0 ? 0 : 1} ${on(from + turn, radius)}`,
              }),
            );
            if (!touch) g.append(svg('path', { d: `M${x} ${y}h${radius + 8}`, class: 'from' }));
            const [tx, ty] = [x + across * (radius + 7), y - Math.sin(middle) * (radius + 11) + 4];
            g.append(
              svg(
                'text',
                { x: tx, y: ty, 'text-anchor': across > 0.35 ? 'start' : across < -0.35 ? 'end' : 'middle' },
                `${digits(touch ? (Math.abs(turn) * 180) / Math.PI : s.degrees)}°`,
              ),
            );
            corners.push(g);
            continue;
          }
        }
      }
      if (s.kind === 'perpendicular' && right.some(pair => pair.includes(i) && pair.includes(j))) continue;
      if (s.kind === 'tangent') {
        const second = after(sketch, j) === i ? i : j; // the one that starts where they touch
        badges.push({
          places: around(sketch.sides[second], [0]),
          rules: [s],
          needed: ruleClass(sketch, s.rule).endsWith('lit'),
        });
      } else for (const i of s.sides) beside[i].push(s);
    }
    beside.forEach((rules, i) => {
      if (!rules.length) return;
      const needed = rules.some(s => ruleClass(sketch, s.rule).endsWith('lit')),
        side = sketch.sides[i];
      if (long(i) < 16 && isStraight(side) && !needed) return;
      badges.push({ places: around(side, [0.5, 0.3, 0.7]), rules, needed });
    });
    return { corners, badges };
  }

  const light = (sides, rule, point) => {
    [lit, litRule, litCorner] = [new Set(sides), rule, point];
    drawPicture();
    lightPoints();
    for (const row of list.querySelectorAll('.rule'))
      row.classList.toggle('lit', rule !== undefined && +row.dataset.rule === rule);
    for (const row of list.querySelectorAll('.side-row')) row.classList.toggle('lit', lit.has(+row.dataset.sides));
  };
  const isPlain = p => p.parts.some(part => part.column !== undefined);
  const lightPoints = () => {
    for (const row of list.querySelectorAll('.point-row'))
      row.classList.toggle('lit', +row.dataset.point === corner || +row.dataset.point === litCorner);
  };
  // what a click on a side's number changes, as `side.name`, or `side.` for a number written in the rule; nothing for a sum of names
  const editOf = i => {
    const size = named.sides[i],
      [first, ...more] = size?.pieces ?? [];
    return size?.number ? `${i}.` : first?.name && !more.length ? `${i}.${first.name}` : undefined;
  };
  const editable = (e, what) => {
    if (what !== undefined) {
      e.dataset.edit = what;
      e.title = 'Change it';
    }
    return e;
  };

  // the size of a side, changed where it is shown
  async function edit(what, within) {
    await reading; // the code may have changed since its places were read
    const [i, name] = [+what.slice(0, what.indexOf('.')), what.slice(what.indexOf('.') + 1)],
      side = sketches[chosen]?.sides[i],
      size = named.sides[i];
    if (!side || !size) return;
    const over = editOf(i) === what; // the field takes the label's place; else it goes under it, and the sum stays in sight
    ctx.edit({
      size,
      piece: size.pieces.find(p => p.name === name),
      over,
      value: over ? (isStraight(side) ? side.length : 1 / Math.abs(side.curvature)) : undefined,
      anchor: () => {
        const at = within.querySelector(`[data-edit="${what}"]`);
        return (within === picture ? at?.closest('text') : at)?.getBoundingClientRect();
      },
      hold: on => {
        held = on && over && within === picture ? i : undefined;
        drawPicture();
      },
    });
  }

  // the rules for the sides clicked, over the foot of the drawing
  function drawOffer() {
    const sketch = sketches[chosen];
    if (corner !== undefined && sketch?.points?.[corner]) return drawCorner(sketch.points[corner]);
    corner = undefined;
    delete offer.dataset.of;
    offer.hidden = !picked.length || !sketch;
    if (offer.hidden) return;
    const sides = picked.map(i => sketch.sides[i]),
      known = picked.map(i => read?.sides[i]),
      apart = sides.some(s => s.file !== sides[0].file);
    const shared = sides.find(s =>
      sketch.sides.some(o => o !== s && o.file === s.file && o.line === s.line && o.column === s.column),
    );
    const names = apart || shared ? undefined : calledAs(known),
      unnamed = shared ?? (!apart && read && sides.find((_, i) => !calledAs([known[i]])));
    const added = names?.filter((n, i) => n !== known[i].called) ?? [];
    const can = names ? choices(sketch, picked, names) : [];
    const bad = refused?.version === ctx.version() ? refused.text : undefined;
    const say = bad
      ? bad
      : unnamed
        ? `${unnamed.name} can't be given a name in the code: it is made in a list, a loop or a longer line`
        : !read && !apart
          ? (unread ?? '')
          : !can.length
            ? 'No rule fits these two'
            : added.length
              ? `A rule names it in the code: let ${added.join(', let ')}`
              : picked.length === 1
                ? 'Click another side for a rule between the two'
                : sketch.solved && !sketch.ways
                  ? 'All is decided already: take another rule out for a new one'
                  : '';
    offer.replaceChildren(
      element('b', { textContent: sides.map(s => s.name).join(' and ') }),
      ...can.map(c => {
        const b = element(
          'button',
          {
            type: 'button',
            disabled: c.there,
            title: c.there ? 'It has this rule already' : c.code,
            onclick: () => add(c.code, names),
          },
          c.kind && icon(c.kind),
          element('span', { textContent: c.title }),
        );
        return b;
      }),
      element('button', {
        type: 'button',
        className: 'close',
        title: 'Pick nothing',
        ariaLabel: 'Pick nothing',
        textContent: '×',
        onclick: () => pick(),
      }),
      say && element('small', { className: bad ? 'bad' : '', textContent: say }),
    );
  }
  // the numbers of a point of the code, over the foot of the drawing: Enter or Tab writes one, and what is worked out is only shown
  function drawCorner(p) {
    const of = JSON.stringify([source?.place, corner, p.parts.map(part => [part.name, part.column !== undefined])]);
    offer.hidden = false;
    if (offer.dataset.of !== of) {
      offer.dataset.of = of;
      offer.replaceChildren(
        element('b', { textContent: `Point ${corner + 1}` }),
        ...p.parts.map((part, k) =>
          part.column === undefined
            ? element('span', {}, part.name && element('i', { textContent: part.name }), element('code', {}))
            : element('label', {}, element('i', { textContent: part.name }), cornerField(k)),
        ),
        element('button', {
          type: 'button',
          className: 'close',
          title: 'Close',
          ariaLabel: 'Close',
          textContent: '×',
          onclick: () => openCorner(),
        }),
        ...(p.parts.every(part => part.column !== undefined)
          ? []
          : [element('small', { textContent: 'What the code works out is changed there' })]),
      );
      offer.querySelector('input')?.select();
    }
    offer.querySelectorAll('input, code').forEach((e, k) => {
      if (e instanceof HTMLInputElement) {
        if (e !== document.activeElement || e.value === e.dataset.was) e.value = p.parts[k].text;
        e.dataset.was = p.parts[k].text;
      } else e.textContent = p.parts[k].text;
    });
  }
  function cornerField(k) {
    const input = element('input', { inputMode: 'decimal', spellcheck: false });
    input.onchange = () => {
      const [n, typed] = [corner, input.value.trim().replace(',', '.')];
      writing = writing.then(() => writeCorner(n, k, input, typed)); // one after the other, as the first moves the next
    };
    input.onkeydown = e => {
      if (e.key !== 'Escape') return;
      e.stopPropagation();
      input.value = input.dataset.was;
      openCorner();
    };
    return input;
  }
  let writing = Promise.resolve();
  async function writeCorner(n, k, input, typed) {
    const points = sketches[chosen]?.points,
      p = points?.[n],
      part = p?.parts[k];
    if (!part || typed === part.text) return;
    const ok = /^-?\d{1,6}(\.\d{1,6})?$/.test(typed) && !(part.name === 'r' && typed.startsWith('-')),
      text = part.text.includes('.') && !typed.includes('.') ? `${typed}.0` : typed; // else Swift may divide whole numbers
    const edit = { file: p.file, line: part.line, column: part.column, old: part.text, new: text };
    if (!ok || !(await ctx.number(edit))) {
      input.value = part.text;
      return;
    }
    // what is after it on its line has moved
    part.text = text;
    for (const other of points.flatMap(o => o.parts))
      if (other.line === edit.line && other.column > edit.column) other.column += text.length - edit.old.length;
    draw();
    follow();
  }
  // without one: none is open any more
  function openCorner(n) {
    corner = n;
    drawOffer();
    drawPicture();
    lightPoints();
    const p = sketches[chosen]?.points?.[n];
    if (p) ctx.look(p.file, p.parts[0].line + 1);
  }

  function pick(i) {
    if (corner !== undefined) openCorner();
    if (sketches[chosen]?.plain) return; // it has no rules to add to
    refused = undefined;
    picked = i === undefined ? [] : picked.includes(i) ? picked.filter(p => p !== i) : [...picked, i].slice(-2);
    drawOffer();
    drawPicture();
  }
  async function add(code, names) {
    const sides = picked.map(i => sketches[chosen].sides[i]);
    for (const b of offer.querySelectorAll('button')) b.disabled = true;
    const text = await ctx.add(code, sides, names);
    if (!text) return pick();
    refused = { text, version: ctx.version() };
    drawOffer();
  }

  // where a rule is written; the line its first side is made on with a letCAD that doesn't say
  const lookAtRule = i => {
    const sketch = sketches[chosen],
      rule = sketch?.rules[i],
      at = rule?.line ? rule : sketch?.sides[rule?.sides[0]];
    if (at) ctx.look(at.file, at.line);
  };

  const pointed = (row, sides, rule, point) => {
    row.onpointerenter = row.onfocus = () => light(sides, rule, point);
    row.onpointerleave = row.onblur = () => light([]);
    return row;
  };

  function drawList() {
    const sketch = sketches[chosen];
    if (!sketch) return list.replaceChildren();
    const sides = sketch.sides.map((side, i) => {
      const free = side.free.filter(what => what !== 'start');
      const row = element(
        'button',
        {
          type: 'button',
          className: `side-row ${stateOf(sketch, i)}`,
          title: 'Show it in the code',
          onclick: e => {
            const at = e.target.closest('[data-edit]');
            if (at) edit(at.dataset.edit, list);
            else {
              pick(i);
              ctx.look(side.file, side.line);
            }
          },
        },
        element('span', { textContent: side.name }),
        element(
          'b',
          {},
          ...(named.sides[i]?.pieces.length
            ? [
                ...named.sides[i].pieces.map(p =>
                  editable(element('i', { textContent: p.text }), p.name && `${i}.${p.name}`),
                ),
                ' = ',
              ]
            : []),
          editable(
            element('span', {
              textContent: isStraight(side) || side.points ? `${digits(side.length)} mm` : size(side),
            }),
            editOf(i),
          ),
          !isStraight(side) &&
            !side.points &&
            !isCircle(side) &&
            `, ${digits((Math.abs(side.curvature * side.length) * 180) / Math.PI)}°`,
        ),
        free.length > 0 && element('small', { textContent: `free: ${free.join(', ')}` }),
      );
      row.dataset.sides = i;
      return element('li', {}, pointed(row, [i]));
    });
    const rules = sketch.rules.map((rule, i) => {
      const row = element(
        'button',
        { type: 'button', className: `rule ${rule.state}`, title: 'Show it in the code', onclick: () => lookAtRule(i) },
        icon(symbol(rule, sketch.sides)?.kind),
        element('span', { textContent: rule.label }),
        named.rules[i] && element('i', { textContent: named.rules[i] }),
        rule.state !== 'holds' &&
          element('small', { textContent: rule.state === 'twice' ? 'already decided, remove it' : 'can’t hold' }),
      );
      row.dataset.rule = i;
      return element('li', {}, pointed(row, rule.sides, i));
    });
    const points = (sketch.points ?? []).map((p, n) => {
      const row = element(
        'button',
        { type: 'button', className: 'point-row', title: `Point ${n + 1}`, onclick: () => openCorner(n) },
        element('small', { textContent: n + 1 }),
        element(
          'span',
          {},
          ...p.parts.flatMap((part, k) => [
            k ? (part.name === 'r' ? '  r ' : ', ') : '',
            element(part.column === undefined ? 'span' : 'i', { textContent: part.text }),
          ]),
        ),
      );
      row.dataset.point = n;
      return element('li', {}, pointed(row, [], undefined, n));
    });
    list.replaceChildren(
      ...sketch.notes.map(note => element('p', { textContent: note })),
      ...(points.length ? [element('h3', { textContent: 'Points' }), element('ul', {}, ...points)] : []),
      ...(sides.length ? [element('h3', { textContent: 'Lines and arcs' }), element('ul', {}, ...sides)] : []),
      ...(rules.length ? [element('h3', { textContent: 'Rules' }), element('ul', {}, ...rules)] : []),
    );
    lightPoints();
  }

  // Asked again when the code or what the sketch is made of changes, not for another size. Until the answer is there the
  // sketch has only its numbers, or the names it had when it's the same sketch
  function readCode() {
    const sketch = sketches[chosen];
    if (!sketch || sketch.plain) {
      read = readOf = undefined;
      return;
    }
    const at = o => [o.file, o.line, o.column],
      made = JSON.stringify([sketch.sides.map(s => [s.name, s.kind, ...at(s)]), sketch.rules.map(at)]),
      asked = `${ctx.version()} ${made}`;
    if (readOf === asked) return;
    if (!readOf?.endsWith(` ${made}`)) read = undefined;
    readOf = asked;
    reading = ctx.read(sketch).then(answer => {
      if (readOf !== asked) return;
      ({ read, problem: unread } = answer);
      draw();
    });
  }

  function draw() {
    if (!open) return;
    readCode();
    const now = makeMenu(),
      labels = menu.map(m => m.label);
    if ([...choice.options].map(o => o.textContent).join('\n') !== labels.join('\n'))
      choice.replaceChildren(...labels.map((name, i) => element('option', { value: i, textContent: name })));
    choice.value = now;
    choice.disabled = menu.length < 2;
    const { state: kind, text } = sketches[chosen] ? summary(sketches[chosen]) : { state: '', text: '' };
    state.className = `drawn-state ${kind}`;
    state.textContent = text;
    picture.setAttribute(
      'aria-label',
      sketches[chosen] ? `Sketch of ${sketches[chosen].sides.length} lines and arcs. ${text}` : '',
    );
    lit = new Set([...lit].filter(i => i < (sketches[chosen]?.sides.length ?? 0)));
    if (!sketches[chosen]?.rules[litRule]) litRule = undefined;
    if (picked.some(i => !sketches[chosen]?.sides[i])) picked = [];
    drawOffer();
    // the list is made again only when it says something else, so a click on it isn't lost while a slider moves
    named = read ? names(sketches[chosen], read) : { sides: [], rules: [] };
    const says = JSON.stringify([sketches[chosen], named]);
    if (list.dataset.says !== says) {
      list.dataset.says = says;
      drawList();
    }
    drawPicture();
  }

  function choose(i) {
    [chosen, view, lit, litRule, picked] = [i, undefined, new Set(), undefined, []];
    corner = litCorner = undefined;
    draw();
  }

  // those with rules, and the other flat shapes of the code; gives the place of the one shown
  function makeMenu() {
    const beside = document.querySelector('main').classList.contains('sketch-beside'),
      isShown = ({ step }) => !!source && step.sketch.file === source.place.file && step.sketch.n === source.place.n;
    const named = ({ step }) =>
      `${step.file.replace('.swift', '')}, line ${step.line}: ${step.starts ? '' : 'after '}${step.title}`;
    const shown = !source
      ? []
      : sketches.length
        ? sketches.map((s, i) => ({ label: label(s, i), go: () => choose(i), is: i === chosen }))
        : [{ label: named(source), go() {}, is: true }];
    const others = shapes.filter(s => !s.rules || ruledAt(s.rules) < 0);
    menu = [
      ...(others.some(isShown) ? [] : shown),
      ...ruled.map((s, i) => ({ label: label(s, i), go: () => openRuled(i, beside), is: !source && i === chosen })),
      ...others.flatMap(s =>
        isShown(s) ? shown : [{ label: named(s), go: () => openStep(s.step, s.rules, beside), is: false }],
      ),
    ];
    return menu.findIndex(m => m.is);
  }

  // ---- the sketch of a step in the list

  // the one with rules that is written there, from 0
  function ruledAt({ file, first, last }) {
    const here = s => s?.sides.some(o => o.file === file && o.line >= first && o.line <= last);
    return here(ruled[chosen]) && !source ? chosen : ruled.findIndex(here);
  }

  // rules: where its `Outline { rules }` is, when it is one
  async function openStep(step, rules, beside = true) {
    if (rules && ruledAt(rules) < 0) await ctx.ask();
    const i = rules ? ruledAt(rules) : -1;
    if (i >= 0) return openRuled(i, beside);
    source = { step, place: step.sketch, isRuled: !!rules };
    [sketches, chosen, view, lit, litRule, picked] = [[], 0, undefined, new Set(), undefined, []];
    corner = litCorner = undefined;
    late.hidden = true;
    toggle(true, beside);
    follow();
  }
  function openRuled(i, beside) {
    [source, sketches] = [undefined, ruled];
    late.hidden = true;
    chosen = i;
    toggle(true, beside);
    choose(i);
  }

  const isMoved = p =>
    p.parts.some(
      ({ line, column, text }) =>
        column !== undefined && !ctx.text(p.file)?.split('\n')[line]?.startsWith(text, column),
    );

  const plain = (sides, n, { isMore, sketches: all, points = [] }) => ({
    plain: true,
    title: `${source.step.starts ? '' : 'after '}${source.step.title}`,
    says: source.isRuled ? '' : 'No rules',
    sides: sides.map(s => ({ ...s, free: [], file: source.step.file, line: source.step.line })),
    points: points[n] ?? [],
    rules: [],
    ways: 0,
    solved: true,
    notes: [
      !source.isRuled &&
        (points[n]?.some(isPlain)
          ? 'It has no rules: its points are given in the code. Click one to change its numbers.'
          : 'It has no rules: its points and sizes are given in the code.'),
      all.length > 1 &&
        `It is made several times and isn't always the same. This is ${n ? `number ${n + 1}` : 'the first'} of ${all.length}${isMore ? ' or more' : ''}, choose another above.`,
    ].filter(Boolean),
  });

  // with the sizes as they are now, one at a time, the latest next
  async function follow() {
    again = true;
    if (asking) return;
    asking = true;
    let tries = 0;
    while (source && again) {
      again = false;
      const mine = source,
        slow = setTimeout(() => {
          if (source === mine) say('Compiling its steps, this takes longest the first time');
        }, 500);
      const answer = await ctx.outline(mine.place);
      clearTimeout(slow);
      if (source !== mine) continue;
      // a number was written since: its points aren't where they were
      if (answer.points?.flat().some(isMoved) && ++tries < 20) {
        again = true;
        await new Promise(r => setTimeout(r, 200));
        continue;
      }
      if (answer.problem) {
        if (again) continue;
        if (sketches.length) say(answer.problem);
        else {
          toggle(false);
          ctx.say(answer.problem);
        }
        continue;
      }
      mine.step = ctx.step(mine.place) ?? mine.step; // its line can be another now
      sketches = answer.sketches.map((sides, n) => plain(sides, n, answer));
      if (!sketches[chosen]) chosen = 0;
      late.hidden = true;
      if (answer.isOlder) say('Save the code to see its new shape');
      draw();
    }
    asking = false;
  }
  function say(text) {
    late.textContent = text;
    late.hidden = false;
  }

  button.onclick = () => {
    if (!open && !ruled.length && shapes.length) return openStep(shapes[0].step, shapes[0].rules, false);
    toggle();
  };
  choice.onchange = () => menu[+choice.value]?.go();
  panel.querySelector('.drawn-fit').onclick = () => {
    view = undefined;
    drawPicture();
  };
  // drawn on the next frame: a press that comes with the pointer would go to an element that is gone by then
  let pointedAt, frame;
  const point = next => {
    pointedAt = next;
    frame ??= requestAnimationFrame(() => {
      frame = undefined;
      const { rule, side, corner: at } = pointedAt,
        sides = sketches[chosen]?.rules[rule]?.sides ?? (side === undefined ? [] : [side]);
      if (litRule !== rule || litCorner !== at || lit.size !== sides.length || !sides.every(i => lit.has(i)))
        light(sides, rule, at);
    });
  };
  picture.addEventListener('pointerover', e => {
    const at = e.target.closest('[data-point]')?.dataset.point;
    if (at !== undefined) return point({ corner: +at });
    const rule = e.target.closest('[data-rule]')?.dataset.rule,
      side = e.target.closest('[data-side]')?.dataset.side;
    point(rule !== undefined ? { rule: +rule } : side !== undefined ? { side: +side } : {});
  });
  picture.addEventListener('pointerleave', () => point({}));
  // pointing redraws the picture, so what is pressed may be another element when it is let go: no `click` then
  const under = e => {
    const at = e.target.closest('[data-point], [data-look], [data-side], [data-edit]');
    if (at?.dataset.point !== undefined) return `point ${at.dataset.point}`;
    return (
      at &&
      (at.dataset.edit !== undefined
        ? `edit ${at.dataset.edit}`
        : at.dataset.look !== undefined
          ? `rule ${at.dataset.look}`
          : `side ${at.dataset.side}`)
    );
  };
  let pressed;
  picture.addEventListener('pointerdown', e => {
    pressed = e.button === 0 ? under(e) : undefined;
  });
  picture.addEventListener('pointerup', e => {
    const what = pressed && under(e) === pressed ? pressed.split(' ') : undefined;
    pressed = undefined;
    if (!what) {
      if (!under(e) && (picked.length || corner !== undefined)) pick();
      return;
    }
    if (what[0] === 'point') return openCorner(+what[1]);
    if (what[0] === 'edit') return edit(what[1], picture);
    if (what[0] === 'rule') return lookAtRule(+what[1]);
    const side = sketches[chosen]?.sides[what[1]];
    if (side) {
      pick(+what[1]);
      ctx.look(side.file, side.line);
    }
  });
  new ResizeObserver(() => {
    if (!open) return;
    panel.style.setProperty('--under', `${covered()}px`);
    drawPicture();
  }).observe(picture);

  return {
    get open() {
      return open;
    },
    // the sketch of a step in the list, see openStep
    openStep,
    // back to the model; false when it is there already
    close() {
      const was = open;
      if (open) toggle(false);
      return was;
    },
    // nothing picked any more; false when nothing was
    unpick() {
      const any = open && (picked.length > 0 || corner !== undefined);
      if (any) pick();
      return any;
    },
    // the flat shapes of the code, as its steps are read again
    shapes(all) {
      shapes = all;
      button.hidden = !open && !ruled.length && !shapes.length;
      if (open) draw();
    },
    // the sketches as they are now
    show(all = []) {
      ruled = all;
      if (source) return void follow();
      const before = sketches[chosen],
        order = s => s?.sides.map(o => `${o.name} ${o.kind}`).join();
      sketches = all;
      // the one looked at stays chosen when another is added before it
      const same = s => s.sides[0]?.file === before?.sides[0]?.file && s.sides[0]?.line === before?.sides[0]?.line;
      if (!sketches[chosen] || !same(sketches[chosen])) chosen = Math.max(sketches.findIndex(same), 0);
      if (order(before) !== order(sketches[chosen])) picked = [];
      late.hidden = true;
      button.hidden = !sketches.length && !shapes.length;
      if (!sketches.length && open) toggle(false);
      draw();
    },
    // the code has changed in a way the running program can't show
    late: say,
    clear() {
      [source, ruled, shapes] = [undefined, [], []];
      [sketches, chosen, view, picked] = [[], 0, undefined, []];
      button.hidden = true;
      if (open) toggle(false);
    },
  };
}
