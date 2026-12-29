// Measuring on the model: a mode in which a click takes a corner, an edge or a face, and a second one shows how far the two are
// apart. The numbers are worked out in view/distances.js, for the parts as they are put together, also while they are shown apart. They
// follow the model when a size changes. Nothing is written in the code.
import * as THREE from 'three';
import { highlight, highlights } from './edges.js';
import { between, edgeOf, faceOf, pointOf } from './distances.js';

const near = { corner: 10, middle: 7, edge: 7 }; // pixels from the pointer
const vectors = flat =>
  Array.from({ length: flat.length / 3 }, (_, i) => new THREE.Vector3(flat[3 * i], flat[3 * i + 1], flat[3 * i + 2]));

// two decimals, or three where the shape has them; about, where it is measured on triangles
function mm(value, about) {
  const short = +value.toFixed(2);
  return `${about ? '≈ ' : ''}${about || Math.abs(short - value) < 7e-4 ? short : +value.toFixed(3)}`;
}
const angle = value => `${+value.toFixed(Math.abs(value - Math.round(value)) < 0.02 ? 0 : 2)}°`;

// ctx: { camera, renderer, redraw, pieces(), hit(e), hitOn(ray), cut() gives the plane of the cut or nothing, face(piece, triangle), entered() }
export function measuring(ctx) {
  const canvas = ctx.renderer.domElement,
    button = document.querySelector('[data-measure]');
  const bar = document.getElementById('measure'),
    say = bar.querySelector('p'),
    list = bar.querySelector('dl');
  const layer = document.getElementById('measured'),
    label = layer.querySelector('b');
  const [line, far0, far1] = layer.querySelectorAll('line'),
    [dotA, dotB, dotOver] = layer.querySelectorAll('circle');
  let on = false;
  let picked = []; // one or two of { piece, shape, key, … }, see pick
  let shown; // what is drawn: { text, ends: [{ piece, at }], beyond }
  let over, moved; // what the pointer is on, and its last event until the next frame
  let drawn = { hover: [], picked: [] };
  let known = new WeakMap(); // by piece: its lines, and its faces as they are asked for

  const idle = keys('Click a corner, an edge or a face. Hold ⌥ for any point on a surface');

  // ---- the shapes of a part, where it is when the parts are put together

  function shapesOf(piece) {
    if (!known.has(piece)) {
      const lines = ['sharp', 'smooth'].flatMap(kind =>
        (piece.lines[kind] ?? []).map(flat => {
          const raw = vectors(flat).map(p => p.add(piece.moved));
          return { ...edgeOf(raw), raw };
        }),
      );
      known.set(piece, { lines, faces: new Map() });
    }
    return known.get(piece);
  }
  function faceAt(piece, f) {
    const { lines, faces } = shapesOf(piece),
      triangles = ctx.face(piece, f);
    if (!faces.has(triangles)) {
      const at = piece.solid.geometry.getAttribute('position'),
        { x, y, z } = piece.moved,
        corners = [];
      for (const t of triangles)
        for (let i = 3 * t; i < 3 * t + 3; i++) corners.push(at.getX(i) + x, at.getY(i) + y, at.getZ(i) + z);
      faces.set(triangles, faceOf(corners, lines));
    }
    return faces.get(triangles);
  }
  // from there to where it is drawn, with the parts apart
  const spread = piece => piece.root.position.clone().sub(piece.moved);

  const cornerOf = (shape, end) =>
    pointOf(
      end === 1
        ? shape.points[0].clone().lerp(shape.points[1], 0.5)
        : (end ? shape.points.at(-1) : shape.points[0]).clone(),
    );
  const takeCorner = (piece, n, end) => ({
    piece,
    n,
    end,
    shape: cornerOf(shapesOf(piece).lines[n], end),
    key: `${piece.name} corner ${n} ${end}`,
  });
  const takeEdge = (piece, n) => ({ piece, n, shape: shapesOf(piece).lines[n], key: `${piece.name} edge ${n}` });
  const takeFace = (piece, f) => ({
    piece,
    f,
    shape: faceAt(piece, f),
    key: `${piece.name} face ${ctx.face(piece, f)[0]}`,
  });

  // ---- what is under the pointer: a corner or the middle of a straight edge, else an edge, else the face

  function pick(e) {
    const found = ctx.hit(e);
    if (e.altKey) {
      if (!found) return;
      const at = found.hit.point.clone().sub(spread(found.piece));
      return { piece: found.piece, free: true, shape: pointOf(at), key: `${found.piece.name} at ${at.toArray()}` };
    }
    const box = canvas.getBoundingClientRect(),
      x = e.clientX - box.left,
      y = e.clientY - box.top;
    const corners = [],
      edges = [];
    for (const piece of ctx.pieces()) {
      if (!piece.root.visible) continue;
      const by = new THREE.Matrix4()
        .multiplyMatrices(ctx.camera.projectionMatrix, ctx.camera.matrixWorldInverse)
        .multiply(new THREE.Matrix4().makeTranslation(spread(piece)));
      shapesOf(piece).lines.forEach((shape, n) => {
        const flat = shape.points.map(p => {
          const v = new THREE.Vector4(p.x, p.y, p.z, 1).applyMatrix4(by);
          return [((v.x / v.w + 1) / 2) * box.width, ((1 - v.y / v.w) / 2) * box.height, v.w];
        });
        let best = near.edge,
          at,
          long = 0;
        for (let i = 1; i < flat.length; i++) {
          const [a, b] = [flat[i - 1], flat[i]];
          if (a[2] <= 0 || b[2] <= 0) continue; // behind the camera
          const dx = b[0] - a[0],
            dy = b[1] - a[1],
            l = dx * dx + dy * dy,
            t = l ? THREE.MathUtils.clamp(((x - a[0]) * dx + (y - a[1]) * dy) / l, 0, 1) : 0;
          long += Math.sqrt(l);
          const away = Math.hypot(a[0] + t * dx - x, a[1] + t * dy - y);
          if (away < best) {
            best = away;
            const deep = t / b[2] / ((1 - t) / a[2] + t / b[2]);
            at = shape.points[i - 1].clone().lerp(shape.points[i], deep);
          }
        }
        if (at) edges.push({ away: best, at, piece, take: () => takeEdge(piece, n) });
        if (shape.whole) return;
        // a short edge keeps room for itself between its ends
        for (const end of shape.kind === 'line' ? [0, 1, 2] : [0, 2]) {
          const p = cornerOf(shape, end).at,
            v = p.clone().applyMatrix4(by),
            away = Math.hypot(((v.x + 1) / 2) * box.width - x, ((1 - v.y) / 2) * box.height - y);
          if (away < Math.min(end === 1 ? near.middle : near.corner, long / 5) && v.z < 1)
            corners.push({
              away: end === 1 ? away + near.corner : away,
              at: p,
              piece,
              take: () => takeCorner(piece, n, end),
            });
        }
      });
    }
    for (const list of [corners, edges]) {
      const first = list
        .sort((a, b) => a.away - b.away)
        .slice(0, 4)
        .find(c => sees(c.at.clone().add(spread(c.piece))));
      if (first) return first.take();
    }
    return found && takeFace(found.piece, found.hit.faceIndex);
  }

  // nothing in front of that place
  function sees(at) {
    if (ctx.cut()?.distanceToPoint(at) < -1e-3) return false;
    const way = at.clone().sub(ctx.camera.position),
      far = way.length();
    const found = ctx.hitOn(new THREE.Raycaster(ctx.camera.position.clone(), way.normalize()));
    return !found || found.hit.distance > far - Math.max(0.05, far * 0.001);
  }

  // ---- drawn on the model

  function mark(what, items) {
    for (const [root, o] of drawn[what]) {
      root.remove(o);
      o.dispose ? o.dispose() : (o.geometry.dispose(), o.material.dispose());
    }
    drawn[what] = items
      .filter(i => i.shape.kind !== 'point')
      .map(({ piece, f, n }) => {
        let o;
        if (f === undefined)
          o = highlight(
            [[...(piece.lines.sharp ?? []), ...(piece.lines.smooth ?? [])][n]],
            highlights[what === 'hover' ? 'hover' : 'selected'],
            what === 'hover' ? 201 : 200,
          );
        else {
          const at = piece.solid.geometry.getAttribute('position'),
            numbers = [];
          for (const t of ctx.face(piece, f))
            for (let i = 3 * t; i < 3 * t + 3; i++) numbers.push(at.getX(i), at.getY(i), at.getZ(i));
          o = new THREE.Mesh(
            new THREE.BufferGeometry().setAttribute('position', new THREE.Float32BufferAttribute(numbers, 3)),
            new THREE.MeshBasicMaterial({
              color: what === 'hover' ? 0xfdba74 : 0xf97316,
              opacity: 0.5,
              transparent: true,
              depthWrite: false,
              side: THREE.DoubleSide,
              polygonOffset: true,
              polygonOffsetFactor: -2,
              polygonOffsetUnits: -2,
              clippingPlanes: ctx.cut() ? [ctx.cut()] : null,
            }),
          );
          o.renderOrder = what === 'hover' ? 201 : 200;
        }
        piece.root.add(o);
        return [piece.root, o];
      });
    ctx.redraw();
  }

  // the line, its ends and its number, over the model, after each frame
  function place() {
    if (!on) return;
    const { width, height } = canvas.getBoundingClientRect();
    const onScreen = ({ piece, at }) => {
      const v = at.clone().add(spread(piece)).project(ctx.camera);
      return v.z < 1 && piece.root.visible ? [((v.x + 1) / 2) * width, ((1 - v.y) / 2) * height] : undefined;
    };
    const dot = (circle, p) => {
      circle.style.display = p ? '' : 'none';
      if (p) {
        circle.setAttribute('cx', p[0]);
        circle.setAttribute('cy', p[1]);
      }
    };
    const draw = (line, a, b) => {
      line.style.display = a && b ? '' : 'none';
      if (a && b) ['x1', 'y1', 'x2', 'y2'].forEach((k, i) => line.setAttribute(k, [...a, ...b][i]));
    };
    dot(dotOver, over?.shape.kind === 'point' ? onScreen({ piece: over.piece, at: over.shape.at }) : undefined);
    const ends = shown?.ends.map(onScreen) ?? [],
      [a, b = a] = ends,
      drawn = ends.length > 0 && ends.every(Boolean);
    const two = drawn && ends.length === 2;
    draw(line, two && a, two && b);
    [far0, far1].forEach((l, i) => {
      const to = shown?.beyond?.[i];
      draw(l, two && to && ends[i], to && onScreen(to));
    });
    dot(dotA, drawn && shown.dots ? a : undefined);
    dot(dotB, two && shown.dots ? b : undefined);
    label.hidden = !drawn;
    // the model for the sizes as they are now isn't there yet
    bar.classList.toggle(
      'late',
      picked.some(p => !p.piece.root.visible),
    );
    bar.classList.toggle(
      'apart',
      picked.length === 2 && spread(picked[0].piece).distanceTo(spread(picked[1].piece)) > 1e-3,
    );
    if (!drawn) return;
    label.textContent = shown.text;
    const long = Math.hypot(a[0] - b[0], a[1] - b[1]),
      up = two && long > label.offsetWidth + 30 ? 0 : 24;
    label.style.transform = `translate(-50%, -50%) translate(${(a[0] + b[0]) / 2}px, ${(a[1] + b[1]) / 2 - up}px)`;
  }

  // ---- the numbers

  // of one: what the label and the bar say, and the other numbers
  function alone(s) {
    const size = mm(s.length ?? 0, s.rough),
      turn = angle(THREE.MathUtils.radToDeg(s.sweep ?? 0)),
      round = s.sweep >= Math.PI + 0.01;
    const across = round ? ['Diameter', `Ø ${mm(2 * s.radius)}`] : ['Radius', `R ${mm(s.radius ?? 0)}`];
    const area = ['Area', `${mm(s.area ?? 0, s.roughArea)} mm²`];
    switch (s.kind) {
      case 'point':
        return {
          what: 'Point',
          text: s.at
            .toArray()
            .map(v => mm(v))
            .join(', '),
          rows: [],
        };
      case 'line':
        return { what: 'Length', text: `${size} mm`, rows: steps(...s.points) };
      case 'circle':
        return {
          what: across[0],
          text: `${across[1]} mm`,
          rows: [...(round ? [] : [['Angle', turn]]), ['Length', `${size} mm`]],
        };
      case 'curve':
        return { what: 'Length', text: `${size} mm`, rows: [] };
      case 'flat':
        return { what: 'Area', text: area[1], rows: [] };
      case 'cylinder':
        return { what: across[0], text: `${across[1]} mm`, rows: [['Height', `${mm(s.height)} mm`], area] };
      case 'sphere':
        return { what: 'Diameter', text: `Ø ${mm(2 * s.radius)} mm`, rows: [area] };
      default:
        return { what: 'Area', text: area[1], rows: [] };
    }
  }
  const middle = s =>
    s.at ??
    s.middle ??
    (s.kind === 'line' ? s.points[0].clone().lerp(s.points[1], 0.5) : s.points[s.points.length >> 1]);
  // along each axis, when it goes along more than one
  function steps(a, b) {
    const by = ['x', 'y', 'z'].map(k => ({ k: k.toUpperCase(), d: Math.abs(a[k] - b[k]) }));
    return by.filter(({ d }) => d > 1e-3).length > 1 ? by.map(({ k, d }) => [k, `${mm(d)} mm`]) : [];
  }

  const names = {
    distance: 'Distance',
    centres: 'Between centres',
    centre: 'From the centre',
    nearest: 'Nearest',
    angle: 'Angle',
    touching: 'Touching',
  };
  function measure() {
    list.replaceChildren();
    say.classList.remove('bad');
    shown = undefined;
    if (!picked.length) say.textContent = idle;
    else if (picked.length === 1) {
      const [{ piece, shape }] = picked,
        { what, text, rows } = alone(shape);
      tell(what, text, [...rows, ['', 'Click another to measure to it']]);
      shown = { text, ends: [{ piece, at: middle(shape) }], dots: shape.kind === 'point' };
    } else {
      const [p, q] = picked;
      /** @type {any} */
      const m = between(p.shape, q.shape),
        text =
          m.says === 'angle' ? angle(m.value) : m.says === 'touching' ? names.touching : `${mm(m.value, m.rough)} mm`;
      const rows = [];
      if (m.near) rows.push(['Nearest', `${mm(m.near.far, m.near.rough)} mm`]);
      if (m.says === 'angle') {
        if (m.value < 89.95) rows.push(['or', angle(180 - m.value)]);
      } else {
        if (m.angle) rows.push(['Angle', angle(m.angle)]);
        if (m.same) rows.push(['', 'Same centre']);
        rows.push(...steps(m.a, m.b));
      }
      tell(m.says === 'touching' ? '' : names[m.says], text, rows);
      // a dashed line from where it ends beside a face or an edge, to that
      const beyond = [
        [p, m.a],
        [q, m.b],
      ].map(([{ piece, shape }, at]) => {
        if (!['line', 'flat'].includes(shape.kind) || m.says === 'angle') return;
        const to = between(shape, pointOf(at)),
          edge = to.near?.a ?? (to.says === 'nearest' ? to.a : undefined);
        return edge && { piece, at: edge };
      });
      shown = {
        text,
        ends:
          m.says === 'angle'
            ? [{ piece: p.piece, at: m.a }]
            : [
                { piece: p.piece, at: m.a },
                { piece: q.piece, at: m.b },
              ],
        beyond,
        dots: m.says !== 'angle',
      };
    }
    mark('picked', picked);
  }
  function tell(what, text, rows) {
    say.replaceChildren(what && `${what} `, Object.assign(document.createElement('b'), { textContent: text }));
    list.replaceChildren(
      ...rows.map(([name, value]) => {
        const row = document.createElement('div');
        row.append(
          Object.assign(document.createElement('dt'), { textContent: name }),
          Object.assign(document.createElement('dd'), { textContent: value }),
        );
        return row;
      }),
    );
  }

  // ---- the pointer

  function hover(next) {
    if (next?.key === over?.key) return;
    over = next;
    mark('hover', next && !picked.some(p => p.key === next.key) ? [next] : []);
  }
  canvas.addEventListener('pointermove', e => {
    if (!on || e.buttons) return;
    if (!moved)
      requestAnimationFrame(() => {
        const at = moved;
        moved = undefined;
        if (on) hover(pick(at));
      });
    moved = { clientX: e.clientX, clientY: e.clientY, altKey: e.altKey };
  });
  canvas.addEventListener('pointerleave', () => {
    if (on) hover();
  });

  // ---- the mode

  function turn(yes) {
    on = yes;
    button.setAttribute('aria-pressed', on);
    bar.hidden = layer.hidden = !on;
    canvas.style.cursor = on ? 'crosshair' : '';
    known = new WeakMap(); // parts may have been moved
    picked = [];
    hover();
    measure();
    if (on) ctx.entered();
  }
  button.onclick = () => turn(!on);
  bar.querySelector('[data-cancel]').onclick = () => turn(false);
  addEventListener(
    'keydown',
    e => {
      if (!on || e.key !== 'Escape') return;
      e.stopImmediatePropagation();
      turn(false);
    },
    true,
  );

  // the same corner, edge or face of the part as it is now. Its edges keep their order while only sizes change
  function again(old, was) {
    const piece = ctx.pieces().find(p => p.name === old.piece.name);
    if (!piece || old.free || !was) return;
    const { lines } = shapesOf(piece),
      before = was.lines;
    if (lines.length !== before.length || lines.some((l, i) => l.kind !== before[i].kind)) return;
    if (old.f === undefined) return old.end === undefined ? takeEdge(piece, old.n) : takeCorner(piece, old.n, old.end);
    // a face is known by the edges round it
    const { rim, kind } = old.shape;
    if (!rim.length) return;
    const [a, b] = lines[rim[0]].raw.map(p => p.clone().sub(piece.moved)),
      at = piece.solid.geometry.getAttribute('position'),
      corner = new THREE.Vector3();
    for (let f = 0; f < at.count / 3; f++) {
      const has = p => [0, 1, 2].some(i => corner.fromBufferAttribute(at, 3 * f + i).distanceTo(p) < 1e-3);
      if (!has(a) || !has(b)) continue;
      const next = takeFace(piece, f);
      if (next.shape.kind === kind && next.shape.rim.join() === rim.join()) return next;
    }
  }

  return {
    on: () => on,
    place,
    click(e) {
      const found = pick(e);
      if (!found) picked = [];
      else if (picked.some(p => p.key === found.key)) picked = picked.filter(p => p.key !== found.key);
      else picked = picked.length === 1 ? [picked[0], found] : [found];
      mark('hover', []);
      measure();
    },
    // another model is on screen, with the old one's parts and what was drawn on them gone
    model() {
      if (!on) return;
      const was = known,
        old = picked;
      known = new WeakMap();
      drawn = { hover: [], picked: [] };
      over = undefined;
      picked = old.map(p => again(p, was.get(p.piece)));
      const lost = picked.includes(undefined);
      if (lost) picked = [];
      measure();
      if (lost) {
        say.textContent = 'The model changed, click what to measure again';
        say.classList.add('bad');
      }
    },
    stop: () => on && turn(false),
  };
}
