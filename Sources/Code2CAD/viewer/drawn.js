// The 2D sketches of the model, `Outline { rules }`, drawn flat over the 3D view: each line and arc with its name and size,
// what the rules leave free, and the rules that disagree. LetCAD's DrawnSketch describes them, with the instant preview.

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

const isStraight = s => Math.abs(s.curvature * s.length) < 1e-6;

// a side as points from its start to its end, a straight one only those two
export function points(side) {
  const turn = side.curvature * side.length, steps = isStraight(side) ? 1 : Math.min(Math.max(Math.ceil(Math.abs(turn) / (Math.PI / 36)), 8), 400);
  return Array.from({ length: steps + 1 }, (_, i) => {
    const at = side.length * i / steps, half = side.curvature * at / 2;
    const chord = Math.abs(half) < 1e-9 ? at : at * Math.sin(half) / half;
    return [side.start[0] + chord * Math.cos(side.heading + half), side.start[1] + chord * Math.sin(side.heading + half)];
  });
}

const flipped = (list, mirror) => list.map(([x, y]) => mirror === 'y' ? [-x, y] : [x, -y]);

export function bounds(sketch) {
  const all = sketch.sides.flatMap(points), every = sketch.mirror ? [...all, ...flipped(all, sketch.mirror)] : all;
  const xs = every.map(p => p[0]), ys = every.map(p => p[1]);
  return { x: Math.min(...xs), y: Math.min(...ys), right: Math.max(...xs), top: Math.max(...ys) };
}

// a side that only moves along with a free one isn't free itself
const isFree = side => side.free.some(what => what !== 'start');

export function summary(sketch) {
  if (!sketch.solved) return { state: 'broken', text: 'Can’t be made' };
  if (sketch.ways) return { state: 'free', text: `Needs ${sketch.ways} more rule${sketch.ways === 1 ? '' : 's'}` };
  if (sketch.rules.some(r => r.state === 'twice')) return { state: 'twice', text: 'Has a rule too many' };
  return { state: 'decided', text: 'Fully decided' };
}

const size = side => isStraight(side) ? digits(side.length) : `R${digits(1 / Math.abs(side.curvature))}`;

// ctx: { ask(), look(file, line) }
export function drawnSketches(ctx) {
  const panel = document.querySelector('#drawn'), button = document.querySelector('#toggle-drawn'), picture = panel.querySelector('svg');
  const list = panel.querySelector('.drawn-list'), choice = panel.querySelector('select'), state = panel.querySelector('.drawn-state'), late = panel.querySelector('.drawn-late');
  let sketches = [], chosen = 0, open = false;
  let view;  // what of the sketch's plane is seen: { x, y, scale }, its middle and the pixels to a millimetre
  let lit = new Set();  // the sides pointed at

  const label = (s, i) => {
    const at = s.sides[0], name = at ? `${at.file.replace('.swift', '')}, line ${at.line}` : `Sketch ${i + 1}`;
    const same = sketches.filter(o => o.sides[0]?.file === at?.file && o.sides[0]?.line === at?.line);
    return same.length > 1 && at ? `${name} (${same.indexOf(s) + 1} of ${same.length})` : name;
  };

  function toggle(on = !open) {
    open = on;
    panel.hidden = !open;
    button.setAttribute('aria-pressed', open);
    button.querySelector('span').textContent = open ? '3D model' : 'Sketch';
    button.title = open ? 'Back to the model' : 'See the model’s 2D sketches with their rules';
    view = undefined;
    if (open) { draw(); ctx.ask(); }
  }

  // it stays still while a slider moves, and is fitted again only when the sketch leaves it or gets small in it
  function place(sketch, width, height) {
    const b = bounds(sketch), w = Math.max(b.right - b.x, 1e-3), h = Math.max(b.top - b.y, 1e-3);
    const beside = Math.min(100, width / 5), above = 48;  // room for the names
    const fits = Math.min(Math.max(width - 2 * beside, 40) / w, Math.max(height - 2 * above, 40) / h);
    if (view) {
      const { x, y, scale } = view, halfW = (width - beside) / 2 / scale, halfH = (height - above) / 2 / scale;
      if (b.x >= x - halfW && b.right <= x + halfW && b.y >= y - halfH && b.top <= y + halfH && scale > fits * 0.45) return;
    }
    view = { x: (b.x + b.right) / 2, y: (b.y + b.top) / 2, scale: fits };
  }

  function grid(width, height, at) {
    const g = svg('g', { class: 'grid' });
    const rough = 28 / view.scale, ten = 10 ** Math.floor(Math.log10(rough)), step = [1, 2, 5, 10].map(n => n * ten).find(n => n >= rough);
    const halfW = width / 2 / view.scale, halfH = height / 2 / view.scale;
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
    const sketch = sketches[chosen], { width, height } = picture.getBoundingClientRect();
    picture.replaceChildren();
    if (!sketch?.sides.length || !width || !height) return;
    picture.setAttribute('viewBox', `0 0 ${width} ${height}`);
    place(sketch, width, height);
    const at = ([x, y]) => [width / 2 + (x - view.x) * view.scale, height / 2 - (y - view.y) * view.scale];
    const path = list => list.map((p, i) => `${i ? 'L' : 'M'}${at(p).map(n => n.toFixed(2)).join(' ')}`).join('');
    const sides = sketch.sides.map(points), all = sides.flat();
    const half = sketch.mirror && sides.map(s => flipped(s, sketch.mirror)).reverse().map(s => [...s].reverse());
    const outline = half ? [...all, ...half.flat()] : all;
    picture.append(grid(width, height, at));
    if (sketch.solved) picture.append(svg('path', { d: path(outline) + 'Z', class: 'inside' }));
    if (half) picture.append(svg('path', { d: half.map(path).join(''), class: 'mirrored' }));
    // names go on the outside: on the right of a side when the outline goes round counterclockwise
    const area = outline.reduce((sum, [x, y], i) => { const [u, v] = outline[(i + 1) % outline.length]; return sum + x * v - u * y; }, 0);
    const texts = [];
    sketch.sides.forEach((side, i) => {
      const line = sides[i], g = svg('g', { class: `side ${stateOf(sketch, i)}${lit.has(i) ? ' lit' : ''}`, 'data-side': i });
      g.append(svg('path', { d: path(line), class: 'reach' }), svg('path', { d: path(line), class: 'stroke' }));
      picture.append(g);
      const [px, py] = at(line[0]), [qx, qy] = at(line.at(-1));
      if (Math.hypot(qx - px, qy - py) < 16 && !lit.has(i) && isStraight(side)) return;
      const heading = side.heading + side.curvature * side.length / 2, out = (area < 0 ? 1 : -1) * Math.PI / 2 + heading;
      const middle = isStraight(side) ? [(line[0][0] + line[1][0]) / 2, (line[0][1] + line[1][1]) / 2] : line[Math.floor(line.length / 2)];
      const [x, y] = at(middle), across = Math.cos(out), up = Math.sin(out);
      const text = svg('text', { x: x + across * 10, y: y - up * 14 + 4, 'text-anchor': across > 0.35 ? 'start' : across < -0.35 ? 'end' : 'middle', class: `${stateOf(sketch, i)}${lit.has(i) ? ' lit' : ''}` });
      text.append(svg('tspan', {}, `${side.name} `), svg('tspan', { class: 'size' }, size(side)));
      texts.push({ text, needed: lit.has(i), long: Math.hypot(qx - px, qy - py) });
    });
    for (const p of sides.map(s => s[0]).concat(sketch.mirror ? [sides.at(-1).at(-1)] : [])) {
      const [cx, cy] = at(p);
      picture.append(svg('circle', { cx, cy, r: 3 }));
    }
    // where names would cover each other the longer side's is kept; pointing at a side shows its own
    const kept = [];
    for (const { text } of texts.sort((a, b) => b.needed - a.needed || b.long - a.long)) {
      picture.append(text);
      const t = text.getBBox();
      if (kept.some(k => t.x < k.x + k.width && k.x < t.x + t.width && t.y < k.y + k.height && k.y < t.y + t.height)) text.remove();
      else kept.push(t);
    }
  }

  const light = sides => {
    lit = new Set(sides);
    drawPicture();
    for (const row of list.querySelectorAll('[data-sides]')) row.classList.toggle('lit', lit.size > 0 && row.dataset.sides.split(',').some(i => i !== '' && lit.has(+i)) && row.classList.contains('side-row'));
  };
  const pointed = (row, sides) => {
    row.onpointerenter = row.onfocus = () => light(sides);
    row.onpointerleave = row.onblur = () => light([]);
    return row;
  };

  function drawList() {
    const sketch = sketches[chosen];
    if (!sketch) return list.replaceChildren();
    const sides = sketch.sides.map((side, i) => {
      const free = side.free.filter(what => what !== 'start');
      const row = element('button', { type: 'button', className: `side-row ${stateOf(sketch, i)}`, title: 'Show it in the code', onclick: () => ctx.look(side.file, side.line) },
        element('span', { textContent: side.name }), element('b', { textContent: isStraight(side) ? `${digits(side.length)} mm` : `R${digits(1 / Math.abs(side.curvature))}, ${digits(Math.abs(side.curvature * side.length) * 180 / Math.PI)}°` }),
        free.length > 0 && element('small', { textContent: `free: ${free.join(', ')}` }));
      row.dataset.sides = i;
      return element('li', {}, pointed(row, [i]));
    });
    const rules = sketch.rules.map(rule => {
      const row = element('span', { className: `rule ${rule.state}` }, rule.label, rule.state !== 'holds' && element('small', { textContent: rule.state === 'twice' ? 'already decided, remove it' : 'can’t hold' }));
      row.dataset.sides = rule.sides;
      return element('li', {}, pointed(row, rule.sides));
    });
    list.replaceChildren(
      ...sketch.notes.map(note => element('p', { textContent: note })),
      ...sides.length ? [element('h3', { textContent: 'Lines and arcs' }), element('ul', {}, ...sides)] : [],
      ...rules.length ? [element('h3', { textContent: 'Rules' }), element('ul', {}, ...rules)] : []);
  }

  function draw() {
    if (!open) return;
    const names = sketches.map(label);
    if ([...choice.options].map(o => o.textContent).join('\n') !== names.join('\n')) choice.replaceChildren(...names.map((name, i) => element('option', { value: i, textContent: name })));
    choice.value = chosen;
    choice.disabled = sketches.length < 2;
    const { state: kind, text } = sketches[chosen] ? summary(sketches[chosen]) : { state: '', text: '' };
    state.className = `drawn-state ${kind}`;
    state.textContent = text;
    picture.setAttribute('aria-label', sketches[chosen] ? `Sketch of ${sketches[chosen].sides.length} lines and arcs. ${text}` : '');
    lit = new Set([...lit].filter(i => i < (sketches[chosen]?.sides.length ?? 0)));
    // the list is made again only when it says something else, so a click on it isn't lost while a slider moves
    const says = JSON.stringify(sketches[chosen]);
    if (list.dataset.says !== says) { list.dataset.says = says; drawList(); }
    drawPicture();
  }

  button.onclick = () => toggle();
  choice.onchange = () => { [chosen, view, lit] = [+choice.value, undefined, new Set()]; draw(); };
  panel.querySelector('.drawn-fit').onclick = () => { view = undefined; drawPicture(); };
  picture.addEventListener('pointerover', e => { const i = e.target.closest('[data-side]')?.dataset.side; if (i !== undefined ? !lit.has(+i) : lit.size) light(i === undefined ? [] : [+i]); });
  picture.addEventListener('pointerleave', () => { if (lit.size) light([]); });
  picture.addEventListener('click', e => { const side = sketches[chosen]?.sides[e.target.closest('[data-side]')?.dataset.side]; if (side) ctx.look(side.file, side.line); });
  new ResizeObserver(() => { if (open) drawPicture(); }).observe(picture);

  return {
    get open() { return open; },
    // the sketches as they are now
    show(all = []) {
      const before = sketches[chosen];
      sketches = all;
      // the one looked at stays chosen when another is added before it
      const same = s => s.sides[0]?.file === before?.sides[0]?.file && s.sides[0]?.line === before?.sides[0]?.line;
      if (!sketches[chosen] || !same(sketches[chosen])) chosen = Math.max(sketches.findIndex(same), 0);
      late.hidden = true;
      button.hidden = !sketches.length;
      if (!sketches.length && open) toggle(false);
      draw();
    },
    // the code has changed in a way the running program can't show
    late(text) { late.textContent = text; late.hidden = false; },
    clear() {
      [sketches, chosen, view] = [[], 0, undefined];
      button.hidden = true;
      if (open) toggle(false);
    },
  };
}
