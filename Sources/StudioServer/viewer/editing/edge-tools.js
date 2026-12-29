// Chamfers, roundings and hollows made on the model: a mode in which clicks take edges, or the faces a hollow leaves open,
// and Apply writes the call in the code of the part they are on. The edges are the lines the page draws; the rule that takes
// them is found by the server, at the end of the part's body (StudioCore's EdgeEdit)
import * as THREE from 'three';
import { highlight, highlights } from '../view/edges.js';

const kinds = {
  chamfer: { size: 1, verb: 'chamfer', name: 'Chamfer' },
  fillet: { size: 2, verb: 'round', name: 'Round' },
  hollow: { size: 2, verb: 'hollow', name: 'Hollow', faces: true },
};
const sides = ['.top', '.bottom', '.front', '.back', '.left', '.right'];

// ctx: { knows(tool), camera, renderer, redraw, post, sizes(), at(part): the step it is shown at, pieces(), owner(part), twins(part), hit(e), keepsEnter(e), entered(), apply(edit) gives what is wrong or nothing }
export function beveling(ctx) {
  const canvas = ctx.renderer.domElement;
  const bar = document.getElementById('bevel'),
    say = bar.querySelector('p'),
    size = bar.querySelector('input[type=number]'),
    variable = bar.querySelector('input[type=checkbox]');
  variable.checked = localStorage.getItem('code2cad.bevel-variable') !== 'no';
  variable.onchange = () => localStorage.setItem('code2cad.bevel-variable', variable.checked ? 'yes' : 'no');
  const [whole, apply] = bar.querySelectorAll('button');
  const buttons = [...document.querySelectorAll('[data-bevel]')];
  let kind; // the call that Apply writes, while the mode is on
  let part,
    edges = new Set(),
    all = false; // what is selected: some of the part's lines, or the part
  let rule,
    turn = 0,
    finding = Promise.resolve(),
    busy = false;
  let over,
    moved,
    drawn = { selected: [], hover: [] };

  let open = new Map(),
    named = new Map(); // hollow: the sides clicked, and what letCAD calls each
  const byFace = () => !!kinds[kind]?.faces;
  const idle = () =>
    keys(
      byFace()
        ? 'Click the face to leave open, ⇧-click for more'
        : 'Click an edge or a face, ⇧-click for more, double-click for the whole part',
    );
  const words = piece => piece.name.replaceAll('_', ' ');
  const stale = () =>
    kind && !ctx.knows(kind)
      ? `Restart letcad, then reload: the one running is older than this page and can't ${kinds[kind].verb} yet`
      : undefined;
  function tell(text, bad = false) {
    say.textContent = text;
    say.classList.toggle('bad', bad);
  }

  // ---- the part's lines, and which of them are round each face

  const topologies = new WeakMap();
  function topology(piece) {
    if (topologies.has(piece)) return topologies.get(piece);
    const cells = new Map(),
      points = [];
    // points of the mesh and of the lines are the same but for rounding
    const id = (x, y, z) => {
      const c = [x, y, z].map(v => Math.floor(v / 0.01));
      for (let i = -1; i < 2; i++)
        for (let j = -1; j < 2; j++)
          for (let k = -1; k < 2; k++) {
            for (const n of cells.get(`${c[0] + i},${c[1] + j},${c[2] + k}`) ?? []) {
              const p = points[n];
              if (Math.abs(p[0] - x) < 0.002 && Math.abs(p[1] - y) < 0.002 && Math.abs(p[2] - z) < 0.002) return n;
            }
          }
      const key = c.join();
      if (!cells.has(key)) cells.set(key, []);
      cells.get(key).push(points.length);
      return points.push([x, y, z]) - 1;
    };
    const between = (a, b) => Math.min(a, b) * 2 ** 26 + Math.max(a, b);
    const lines = piece.lines.sharp.map(l =>
      Array.from({ length: l.length / 3 }, (_, i) => new THREE.Vector3(l[3 * i], l[3 * i + 1], l[3 * i + 2])),
    );
    const walls = new Map(); // side of a triangle: the line it is on, or -1 for one between smooth faces
    const wall = (list, n) =>
      list
        .map(p => id(p.x, p.y, p.z))
        .forEach((b, i, ids) => {
          if (i) walls.set(between(ids[i - 1], b), n);
        });
    (piece.lines.smooth ?? []).forEach(l =>
      wall(
        Array.from({ length: l.length / 3 }, (_, i) => ({ x: l[3 * i], y: l[3 * i + 1], z: l[3 * i + 2] })),
        -1,
      ),
    );
    lines.forEach(wall);
    const at = piece.solid.geometry.getAttribute('position'),
      sides = [],
      beside = new Map();
    for (let f = 0; f < at.count / 3; f++) {
      const v = [0, 1, 2].map(i => id(at.getX(3 * f + i), at.getY(3 * f + i), at.getZ(3 * f + i)));
      sides.push([between(v[0], v[1]), between(v[1], v[2]), between(v[2], v[0])]);
      for (const s of sides[f]) beside.has(s) ? beside.get(s).push(f) : beside.set(s, [f]);
    }
    const faces = new Map(); // triangle: the lines round its face
    const round = first => {
      if (faces.has(first)) return faces.get(first);
      const found = Object.assign(new Set(), { triangles: [first] }),
        stack = [first];
      faces.set(first, found);
      while (stack.length) {
        for (const s of sides[stack.pop()]) {
          const n = walls.get(s);
          if (n !== undefined) {
            if (n >= 0) found.add(n);
            continue;
          }
          for (const f of beside.get(s))
            if (!faces.has(f)) {
              faces.set(f, found);
              found.triangles.push(f);
              stack.push(f);
            }
        }
      }
      return found;
    };
    const made = {
      lines,
      round,
      side: outerSide(at, round),
      sizes: new THREE.Box3().setFromBufferAttribute(at).getSize(new THREE.Vector3()),
    };
    topologies.set(piece, made);
    return made;
  }

  // The flat faces a hollow opens with the one of that triangle: all those as far out that way, as `.top` means. `points` has one
  // inside each. Nothing for a face that is round, or that the part goes past
  function outerSide(at, round) {
    const known = new Map(),
      corner = (f, i) => new THREE.Vector3().fromBufferAttribute(at, 3 * f + i);
    const facing = f =>
      corner(f, 1)
        .sub(corner(f, 0))
        .cross(corner(f, 2).sub(corner(f, 0)));
    return first => {
      if (known.has(first)) return known.get(first);
      const normal = facing(first).normalize(),
        far = corner(first, 0).dot(normal),
        triangles = [];
      let flat = normal.length() > 0.5;
      for (let i = 0, p = new THREE.Vector3(); flat && i < at.count; i++)
        flat = p.fromBufferAttribute(at, i).dot(normal) < far + 0.002;
      const lies = f =>
        [0, 1, 2].every(i => Math.abs(corner(f, i).dot(normal) - far) < 0.002) && facing(f).dot(normal) > 0;
      if (flat) for (let f = 0; f < at.count / 3; f++) if (lies(f)) triangles.push(f);
      const inside = new Set(triangles),
        points = [],
        seen = new Set();
      for (const f of triangles) {
        const face = round(f);
        if (seen.has(face)) continue;
        seen.add(face);
        flat &&= face.triangles.every(t => inside.has(t)); // else it curves away
        const widest = face.triangles.reduce((a, b) => (facing(b).length() > facing(a).length() ? b : a));
        points.push(corner(widest, 0).add(corner(widest, 1)).add(corner(widest, 2)).divideScalar(3).toArray());
      }
      const found = flat && triangles.length ? { key: triangles[0], triangles, points, normal } : undefined;
      for (const f of found ? triangles : [first]) known.set(f, found);
      return found;
    };
  }

  // what a click there takes: the line within a few pixels, or those round the face
  function under({ piece, hit }) {
    const { lines, round } = topology(piece);
    const point = piece.solid.worldToLocal(hit.point.clone()),
      near = new THREE.Vector3(),
      segment = new THREE.Line3();
    const away = ctx.camera.position.distanceTo(hit.point);
    let best = (7 * 2 * away * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2))) / (canvas.clientHeight || 1),
      found;
    lines.forEach((line, n) => {
      for (let i = 1; i < line.length; i++) {
        const d = segment
          .set(line[i - 1], line[i])
          .closestPointToPoint(point, true, near)
          .distanceTo(point);
        if (d < best) [best, found] = [d, n];
      }
    });
    return found !== undefined ? [found] : [...round(hit.faceIndex)];
  }

  function draw(what, piece, numbers) {
    for (const [root, o] of drawn[what]) {
      root.remove(o);
      o.dispose ? o.dispose() : (o.geometry.dispose(), o.material.dispose());
    }
    drawn[what] = [];
    if (piece && numbers.length) {
      const { lines } = topology(piece);
      const line = highlight(
        numbers.map(n => lines[n].flatMap(p => p.toArray())),
        highlights[what],
        what === 'hover' ? 201 : 200,
      );
      piece.root.add(line);
      drawn[what] = [[piece.root, line]];
    }
    ctx.redraw();
  }

  function fill(what, piece, faces, color, opacity) {
    draw(what);
    if (!piece || !faces.length) return;
    const at = piece.solid.geometry.getAttribute('position'),
      numbers = [];
    for (const f of faces.flatMap(s => s.triangles))
      for (let i = 3 * f; i < 3 * f + 3; i++) numbers.push(at.getX(i), at.getY(i), at.getZ(i));
    const mesh = new THREE.Mesh(
      new THREE.BufferGeometry().setAttribute('position', new THREE.Float32BufferAttribute(numbers, 3)),
      new THREE.MeshBasicMaterial({
        color,
        opacity,
        transparent: true,
        depthWrite: false,
        side: THREE.DoubleSide,
        polygonOffset: true,
        polygonOffsetFactor: -2,
        polygonOffsetUnits: -2,
      }),
    );
    mesh.renderOrder = what === 'hover' ? 201 : 200;
    piece.root.add(mesh);
    drawn[what] = [[piece.root, mesh]];
    ctx.redraw();
  }

  // ---- the selection

  const pieceOf = name => ctx.pieces().find(p => p.name === name);
  function clear(text = stale() ?? idle(), bad = !!stale()) {
    turn++;
    [part, edges, all, rule] = [undefined, new Set(), false, undefined];
    open = new Map();
    draw('selected');
    tell(text, bad);
    apply.disabled = true;
  }

  function select(piece, numbers, everything = false) {
    if (!ctx.owner(piece.name))
      return clear(`${words(piece)} isn't made by a struct of its own, ${kinds[kind].verb} it in the code`, true);
    [part, edges, all, rule] = [piece.name, new Set(numbers), everything, undefined];
    const mine = ++turn,
      also = alsoText(piece);
    draw('selected', piece, everything ? topology(piece).lines.map((_, n) => n) : [...edges]);
    apply.disabled = false;
    if (everything) {
      tell(`The whole ${words(piece)}${also}`);
      return;
    }
    tell('Finding the edges…');
    finding = find(piece, mine, also);
  }

  const alsoText = piece => {
    const n = ctx.twins(piece.name);
    return n > 1 ? `. All ${n} parts made by ${ctx.owner(piece.name)} get it` : '';
  };

  // the sides a hollow leaves open, none for closed all round
  function openUp(piece, faces) {
    if (!ctx.owner(piece.name))
      return clear(`${words(piece)} isn't made by a struct of its own, hollow it in the code`, true);
    [part, edges, all, rule, open] = [piece.name, new Set(), !faces.size, undefined, faces];
    const mine = ++turn,
      also = alsoText(piece);
    if (all)
      draw(
        'selected',
        piece,
        topology(piece).lines.map((_, n) => n),
      );
    else fill('selected', piece, [...faces.values()], 0xf97316, 0.65);
    apply.disabled = false;
    if (all)
      return tell(`${words(piece)}, closed all round: the room inside won't show unless you cut the view${also}`);
    tell('Finding the side…');
    // one after the other: the server drops a question for the next one
    finding = finding
      .then(() => nameSides(piece, mine, also))
      .catch(() => {
        if (mine === turn) clear('The side could not be found', true);
      });
  }

  async function nameSides(piece, mine, also) {
    for (const [key, side] of open) {
      if (mine !== turn) return;
      const id = `${piece.name} ${key}`;
      if (named.has(id)) continue;
      const answer = await ask(piece, side.points, 0.001);
      if (mine !== turn) return;
      if (typeof answer === 'string') return clear(answer, true);
      if (!sides.includes(answer.rule))
        return clear(
          "That face can't be left open: it has to be the top, bottom, front, back, left or right of the part as its code makes it",
          true,
        );
      named.set(id, answer.rule);
    }
    if (mine !== turn) return;
    const names = sides.filter(s => [...open.keys()].some(key => named.get(`${piece.name} ${key}`) === s));
    rule = names.length === 1 ? names[0] : `[${names.join(', ')}]`;
    tell(`Open: ${names.map(s => s.slice(1)).join(', ')}${also}`);
  }

  // how thick a wall can get before two of them meet
  function thickest(piece) {
    const { sizes } = topology(piece),
      normals = [...open.values()].map(s => s.normal);
    return Math.min(
      ...['x', 'y', 'z'].map(
        axis => sizes[axis] / Math.max(0, 2 - normals.filter(n => Math.abs(n[axis]) > 0.999).length),
      ),
    );
  }

  function clickFace({ piece, hit }, more) {
    const side = topology(piece).side(hit.faceIndex);
    if (!side) return tell('Only a flat face on the outside of the part can be left open', true);
    if (!more || !part) return openUp(piece, new Map([[side.key, side]]));
    if (piece.name !== part) return tell('One part at a time: apply this one first', true);
    const next = new Map(open);
    next.delete(side.key) || next.set(side.key, side);
    next.size ? openUp(piece, next) : clear();
  }

  // the rule for those points, or what is wrong
  async function ask(piece, points, reach) {
    const reply = await ctx
      .post('/pick', {
        values: ctx.sizes(),
        at: ctx.at(piece.name),
        pick: { file: `code2cad-${ctx.owner(piece.name)}`, line: 1, part: piece.name, points, reach },
      })
      .catch(() => undefined);
    const answer = reply?.ok ? await reply.json() : undefined;
    if (!answer)
      return !reply
        ? "The builder isn't running"
        : reply.status === 409
          ? 'Wait for the code to compile, then click again'
          : `The ${byFace() ? 'side' : 'edges'} could not be found`;
    if (answer.error)
      return answer.error.includes('code2cad-')
        ? `The body of ${ctx.owner(piece.name)} isn't one solid with its modifiers, ${kinds[kind]?.verb ?? 'change'} it in the code`
        : answer.error;
    return answer;
  }

  async function find(piece, mine, also) {
    const { lines } = topology(piece);
    // a point on each line, so that the server finds the same ones
    const points = [...edges].map(n => {
      const line = lines[n],
        i = line.length >> 1;
      return (line.length > 2 ? line[i] : line[0].clone().lerp(line[1], 0.5)).toArray();
    });
    const answer = await ask(piece, points, 0.1);
    if (mine !== turn) return;
    if (typeof answer === 'string') return clear(answer, true);
    rule = answer.rule;
    tell(
      `${answer.count} edge${answer.count === 1 ? '' : 's'}: ${rule}${also}${answer.stable ? '' : '. By position, so it won’t follow when sizes change'}`,
      !answer.stable,
    );
  }

  function click(found, more) {
    if (busy) return;
    if (stale()) return clear();
    if (!found) return more ? undefined : clear();
    if (byFace()) return clickFace(found, more);
    const { piece } = found,
      numbers = under(found);
    if (!numbers.length) return tell('There is no sharp edge there', true);
    if (!more || !part) return select(piece, numbers);
    if (piece.name !== part) return tell('One part at a time: apply this one first', true);
    if (all) return select(piece, numbers);
    const next = new Set(edges),
      has = numbers.every(n => next.has(n));
    for (const n of numbers) has ? next.delete(n) : next.add(n);
    next.size ? select(piece, next) : clear();
  }

  canvas.addEventListener('dblclick', e => {
    const found = kind && !busy && !byFace() && !stale() && ctx.hit(e);
    if (found) select(found.piece, [], true);
  });
  whole.onclick = () => {
    if (stale()) return clear();
    const pieces = ctx.pieces(),
      piece = pieceOf(part) ?? (pieces.length === 1 ? pieces[0] : undefined);
    if (!piece) return tell(byFace() ? 'Click the part first' : 'Click the part first, or double-click it', true);
    byFace() ? openUp(piece, new Map()) : select(piece, [], true);
  };

  // ---- hovering

  canvas.addEventListener('pointermove', e => {
    if (!kind || busy || e.buttons) return;
    if (!moved)
      requestAnimationFrame(() => {
        const found = kind && ctx.hit(moved);
        moved = undefined;
        if (byFace()) {
          const side = found && topology(found.piece).side(found.hit.faceIndex),
            key = side && `${found.piece.name} side ${side.key}`;
          if (key !== over) fill('hover', found?.piece, side ? [side] : [], 0xfdba74, 0.5);
          over = key;
          return;
        }
        const numbers = found ? under(found) : [],
          key = found && numbers.length ? `${found.piece.name} ${numbers}` : undefined;
        if (key === over) return;
        over = key;
        draw('hover', key && found.piece, numbers);
      });
    moved = { clientX: e.clientX, clientY: e.clientY };
  });
  canvas.addEventListener('pointerleave', () => {
    over = undefined;
    if (kind) draw('hover');
  });

  // ---- the mode

  function start(name) {
    if (busy && name) return;
    const switched = kind && name && !stale() && ctx.knows(name) && !kinds[name].faces && !byFace(); // between chamfer and round, what is selected stays
    kind = name;
    for (const b of buttons) b.setAttribute('aria-pressed', b.dataset.bevel === kind);
    bar.hidden = !kind;
    canvas.style.cursor = kind ? 'crosshair' : '';
    if (kind) {
      size.value = kinds[kind].size;
      bar.setAttribute('aria-label', kinds[kind].name);
      apply.textContent = kinds[kind].name;
      whole.textContent = byFace() ? 'Closed inside' : 'Whole part';
      byFace() ? delete whole.dataset.tip : (whole.dataset.tip = 'Double-click');
      whole.title = byFace()
        ? 'No open side: the room inside can only be seen by cutting the view, and a printer may need to put supports in it'
        : '';
      size.previousElementSibling.textContent = byFace() ? 'Wall' : 'Size';
      size.setAttribute('aria-label', byFace() ? 'Wall thickness in mm' : 'Size in mm');
      size.title = byFace() ? 'Wall thickness' : '';
    }
    if (switched) return;
    clear();
    over = undefined;
    draw('hover');
    if (kind) ctx.entered();
  }
  for (const b of buttons) b.onclick = () => start(kind === b.dataset.bevel ? undefined : b.dataset.bevel);
  bar.querySelector('[data-cancel]').onclick = () => start();

  bar.onsubmit = async e => {
    e.preventDefault();
    if (busy || !part) return;
    const value = Number(size.value);
    if (!(value > 0)) return tell('Give a size above 0 mm', true);
    const piece = pieceOf(part),
      limit = byFace() && piece ? thickest(piece) : undefined;
    if (limit !== undefined && value >= limit - 1e-6)
      return tell(`Too thick: the walls would meet, keep it under ${Math.floor(limit * 100) / 100} mm`, true);
    busy = apply.disabled = true;
    const mine = turn;
    await finding;
    if (mine === turn && part && (all || rule)) {
      kinds[kind].size = value;
      const problem = await ctx.apply({
        owner: ctx.owner(part),
        step: kind,
        size: value,
        rule: all ? undefined : rule,
        limit: Number.isFinite(limit) ? limit : undefined,
        variable: variable.checked,
      });
      if (problem) tell(problem, true);
      else clear();
    }
    busy = false;
    apply.disabled = !part;
  };
  addEventListener(
    'keydown',
    e => {
      if (!kind) return;
      if (e.key === 'Escape') {
        e.stopImmediatePropagation();
        start();
      } else if (e.key === 'Enter' && part && !ctx.keepsEnter(e)) {
        e.preventDefault();
        bar.requestSubmit();
      }
    },
    true,
  );

  // another model is on screen: its lines are others
  function model() {
    named = new Map();
    over = undefined;
    drawn = { selected: [], hover: [] };
    if (kind && part) clear(`The model changed, click the ${byFace() ? 'faces' : 'edges'} again`);
  }
  return {
    on: () => !!kind,
    click,
    model,
    stop: () => kind && start(),
    // for holes: the outer flat side a triangle is in, those of its face, and what letCAD calls the edges there
    side: (piece, f) => topology(piece).side(f),
    face: (piece, f) => topology(piece).round(f).triangles,
    ask,
  };
}
