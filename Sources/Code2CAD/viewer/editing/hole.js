// Holes and cutouts made on the model: a mode in which a click on a surface places one, a drag moves it, and Apply writes it in the
// code of the part it is on, as `.cut(on: .front) { Circle(d: 5).at(x: 10) }` (Code2CADCore's HoleStep). Until the model
// is built with it, the page only draws its outline.
import * as THREE from 'three';

// letCAD's Parts: ISO 273's normal clearance for a screw, and a USB-C receptacle with 0.25 mm round it
const screws = { 2: 2.4, 2.5: 2.9, 3: 3.4, 4: 4.5, 5: 5.5, 6: 6.6, 8: 9 };
const port = { width: 9.44, height: 3.76 };
const world = { x: new THREE.Vector3(1, 0, 0), y: new THREE.Vector3(0, 1, 0), z: new THREE.Vector3(0, 0, 1) };
// each side as letCAD draws on it, seen from outside: right, up, and out of the solid
export const sides = {
  top: ['x', 'y', 'z'],
  bottom: ['x', '-y', '-z'],
  front: ['x', 'z', '-y'],
  back: ['-x', 'z', 'y'],
  right: ['y', 'z', 'x'],
  left: ['-y', 'z', '-x'],
};
export const along = (axes, name) => (name[0] === '-' ? axes[name[1]].clone().negate() : axes[name].clone());
const tidy = value => +value.toFixed(3);

// ctx: { knows(), camera, renderer, redraw, pieces(), owner(part), twins(part), hit(e), keepsEnter(e), side(piece, face), face(piece, face), ask(piece, points, reach),
//        entered(), look(owner) gives what matters of the code or a text, apply(owner, hole) gives what is wrong or nothing }
export function holing(ctx) {
  const canvas = ctx.renderer.domElement,
    button = document.querySelector('[data-hole]');
  const bar = document.getElementById('hole'),
    say = bar.querySelector('p'),
    apply = bar.querySelector('[type=submit]');
  const field = Object.fromEntries([...bar.querySelectorAll('[name]')].map(f => [f.name, f]));
  let on = false,
    busy = false,
    turn = 0,
    dragging,
    over = false;
  let spot; // where the hole is: near, how far the surface is under the side. { part, look, side, u, v, n, low, high, near, x, y }, x and y from the middle of the side
  let drawn = [];

  const idle = 'Click the surface to cut, then drag the hole into place';
  const words = piece => piece.name.replaceAll('_', ' ');
  function tell(text, bad = false) {
    say.textContent = text;
    say.classList.toggle('bad', bad);
  }
  const pieceOf = name => ctx.pieces().find(p => p.name === name);

  // ---- its shape, as the bar has it

  const kind = () => field.kind.value;
  function measures() {
    if (kind() === 'screw') return { width: screws[field.screw.value], height: screws[field.screw.value] };
    if (kind() === 'usbc') return port;
    const width = Number(field.width.value);
    return { width, height: kind() === 'circle' ? width : Number(field.height.value) };
  }
  const isRound = () => ['circle', 'screw'].includes(kind());
  const turned = () => ['slot', 'usbc'].includes(kind()) && field.upright.checked;

  // round it, from its middle
  function outline() {
    let { width: w, height: h } = measures();
    if (!(w > 0 && h > 0)) return [];
    const points = [],
      r = isRound() ? w / 2 : h / 2;
    if (kind() === 'rectangle') points.push([-w / 2, -h / 2], [w / 2, -h / 2], [w / 2, h / 2], [-w / 2, h / 2]);
    else {
      const straight = Math.max(0, w / 2 - r);
      for (let i = 0; i <= 48; i++) {
        const a = -Math.PI / 2 + (i * Math.PI) / 24,
          right = i <= 24;
        points.push([(right ? straight : -straight) + r * Math.cos(a), r * Math.sin(a)]);
      }
    }
    return turned() ? points.map(([x, y]) => [-y, x]) : points;
  }

  // ---- the side it is on

  // which way the part's own right, back and up go on the model, as it may be turned there; a text when that can't be told
  const known = new WeakMap();
  async function axesOf(piece, look) {
    if (!look.turns) return world;
    if (known.has(piece)) return known.get(piece);
    const at = piece.solid.geometry.getAttribute('position'),
      found = {},
      tried = [],
      furthest = new Map();
    const enough = () => Object.keys(found).length > (look.mirrors ? 2 : 1);
    for (let f = 0; f < at.count / 3; f++) {
      const way = normal(piece, f),
        key = way
          .toArray()
          .map(d => Math.round(d * 500))
          .join(),
        far = way.dot(new THREE.Vector3().fromBufferAttribute(at, 3 * f));
      if (!(furthest.get(key)?.far >= far)) furthest.set(key, { f, far });
    }
    for (const { f } of furthest.values()) {
      if (enough()) break;
      const side = ctx.side(piece, f);
      // of two opposite sides one is enough, and of the others only those square to it
      if (!side || tried.some(n => Math.abs(n.dot(side.normal)) > 1e-3)) continue;
      const answer = await ctx.ask(piece, side.points, 0.001);
      if (typeof answer === 'string') return answer;
      const name = sides[answer.rule.slice(1)]?.[2];
      if (!name) continue;
      tried.push(side.normal);
      found[name.at(-1)] = side.normal.clone().multiplyScalar(name[0] === '-' ? -1 : 1);
    }
    const { x, y, z } = found,
      count = Object.keys(found).length;
    // a round part has only its ends: it is taken to stand as it was made when they do
    const axes =
      count === 3
        ? found
        : count === 2
          ? { x: x ?? y.clone().cross(z), y: y ?? z.clone().cross(x), z: z ?? x.clone().cross(y) }
          : count === 1 && Object.entries(found).every(([name, way]) => way.dot(world[name]) > 0.999)
            ? world
            : undefined;
    if (!axes) return `${words(piece)} is turned on the model in a way Studio can't follow, cut it in the code`;
    known.set(piece, axes);
    return axes;
  }

  function normal(piece, f) {
    const at = piece.solid.geometry.getAttribute('position'),
      [a, b, c] = [0, 1, 2].map(i => new THREE.Vector3().fromBufferAttribute(at, 3 * f + i));
    return b.sub(a).cross(c.sub(a)).normalize();
  }

  const measure = (piece, way) => {
    const at = piece.solid.geometry.getAttribute('position'),
      p = new THREE.Vector3();
    let low = Infinity,
      high = -Infinity;
    for (let i = 0; i < at.count; i++) {
      const d = p.fromBufferAttribute(at, i).dot(way);
      low = Math.min(low, d);
      high = Math.max(high, d);
    }
    return [low, high];
  };

  // from the place on the side to the part's coordinates, `down` into the solid
  const point = (x, y, down) =>
    spot.u
      .clone()
      .multiplyScalar((spot.low[0] + spot.high[0]) / 2 + x)
      .addScaledVector(spot.v, (spot.low[1] + spot.high[1]) / 2 + y)
      .addScaledVector(spot.n, spot.high[2] - down);

  // how far down the solid starts and ends there, one pair for each wall
  function walls(piece, x, y) {
    const from = piece.solid.localToWorld(point(x, y, -1)),
      to = piece.solid.localToWorld(point(x, y, 0));
    const ray = new THREE.Raycaster(from, to.sub(from).normalize());
    const at = ray.intersectObject(piece.solid, false).map(h => h.distance - 1),
      ends = at.filter((d, i) => !i || d - at[i - 1] > 1e-3);
    return Array.from({ length: ends.length >> 1 }, (_, i) => [ends[2 * i], ends[2 * i + 1]]);
  }

  async function place(found) {
    const { piece, hit } = found,
      owner = ctx.owner(piece.name),
      mine = ++turn;
    if (!owner) return clear(`${words(piece)} isn't made by a struct of its own, cut it in the code`, true);
    tell('Finding the side…');
    const look = await ctx.look(owner);
    if (mine !== turn) return;
    const axes = typeof look === 'string' ? look : await axesOf(piece, look);
    if (mine !== turn) return;
    if (typeof axes === 'string') return clear(axes, true);
    const out = normal(piece, hit.faceIndex);
    const [side, ways] = Object.entries(sides)
      .map(([name, s]) => [name, s.map(a => along(axes, a))])
      .reduce((a, b) => (b[1][2].dot(out) > a[1][2].dot(out) ? b : a));
    const [u, v, n] = ways,
      flat = ctx.face(piece, hit.faceIndex).every(f => normal(piece, f).dot(out) > 0.9999);
    if (flat && n.dot(out) < 0.999)
      return clear('That face is sloped, cut it in the code with .cut(onFace: .sloped)', true);
    const [lu, hu] = measure(piece, u),
      [lv, hv] = measure(piece, v),
      [ln, hn] = measure(piece, n),
      at = piece.solid.worldToLocal(hit.point.clone());
    const near = hn - at.dot(n);
    const next = { part: piece.name, look, side, u, v, n, low: [lu, lv, ln], high: [hu, hv, hn], near, x: 0, y: 0 };
    const same = spot?.part === next.part && spot.side === side;
    spot = next;
    const [x, y] = [at.dot(u) - (lu + hu) / 2, at.dot(v) - (lv + hv) / 2];
    const first = walls(piece, x, y)[0]?.[0];
    if (first !== undefined && first < near - 0.1)
      return clear(`Something of ${words(piece)} is in front of that face, and would be cut too`, true);
    // a connector is put in by its height from the bottom, which stays when the part gets taller
    if (!same) field.from.value = kind() === 'usbc' && !['top', 'bottom'].includes(String(side)) ? 'bottom' : 'center';
    move(x, y, reach(hit.point));
    apply.disabled = false;
    const twins = ctx.twins(piece.name);
    tell(
      `On the ${side} of ${words(piece)}, drag it into place${twins > 1 ? `. All ${twins} parts made by ${owner} get it` : ''}`,
    );
  }

  // a few pixels there, in mm
  const reach = at =>
    (8 * 2 * ctx.camera.position.distanceTo(at) * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2))) /
    (canvas.clientHeight || 1);

  // where x and y are measured from, on the side
  const origin = () => {
    const [w, h] = [0, 1].map(i => (spot.high[i] - spot.low[i]) / 2);
    return { center: [0, 0], bottom: [0, -h], top: [0, h], left: [-w, 0], right: [w, 0] }[field.from.value];
  };

  // to there or near it: in the middle, or at a half millimetre from where it is measured
  function move(x, y, near) {
    const from = origin(),
      half = [0, 1].map(i => (spot.high[i] - spot.low[i]) / 2);
    [spot.x, spot.y] = [x, y].map((d, i) =>
      Math.abs(d) < near ? 0 : THREE.MathUtils.clamp(Math.round((d - from[i]) * 2) / 2 + from[i], -half[i], half[i]),
    );
    write();
    draw();
  }
  function write() {
    const from = origin();
    [field.x.value, field.y.value] = [tidy(spot.x - from[0]), tidy(spot.y - from[1])];
  }

  // ---- how deep: what the code says of it, from the walls under its middle and its outline

  function depth() {
    if (field.depth.value === 'mm') {
      const deep = Number(field.deep.value);
      return deep > 0 ? { depth: tidy((spot.near > 0.05 ? spot.near : 0) + deep) } : undefined;
    }
    const through = spot.look.hollows ? { all: true } : {};
    if (field.depth.value === 'all') return through;
    const piece = pieceOf(spot.part),
      round = outline();
    const under = [[0, 0], ...round.filter((_, i) => i % Math.ceil(round.length / 12) === 0)]
      .map(([x, y]) => walls(piece, spot.x + x * 0.98, spot.y + y * 0.98))
      .filter(w => w.length);
    if (!under.length) return through;
    const end = Math.max(...under.map(w => w[0][1])),
      next = Math.min(...under.map(w => w[1]?.[0] ?? Infinity)),
      thin = Math.min(...under.map(w => w[0][1] - w[0][0]));
    // a cut goes 1 mm further than the wall of a hollow
    if (spot.look.hollow && end < thin + 0.9) return {};
    return next > end && next < Infinity
      ? { depth: Math.ceil((end + Math.min(1, (next - end) / 2)) * 10 - 1e-6) / 10 }
      : through;
  }

  // ---- drawn on the model

  function erase() {
    for (const [root, o] of drawn) {
      root.remove(o);
      o.geometry.dispose();
      o.material.dispose();
    }
    drawn = [];
    ctx.redraw();
  }

  function draw() {
    erase();
    const piece = spot && pieceOf(spot.part),
      round = outline();
    if (!piece || !round.length) return;
    const add = (o, order) => {
      o.renderOrder = order;
      piece.root.add(o);
      drawn.push([piece.root, o]);
      return o;
    };
    const on3D = ([x, y]) => point(spot.x + x, spot.y + y, spot.near);
    const line = (points, color, Kind = THREE.Line) =>
      add(
        new Kind(
          new THREE.BufferGeometry().setFromPoints(points),
          new THREE.LineBasicMaterial({ color, depthTest: false, transparent: true }),
        ),
        203,
      );
    const flat = new THREE.ShapeGeometry(new THREE.Shape(round.map(p => new THREE.Vector2(p[0], p[1])))),
      at = flat.getAttribute('position');
    for (let i = 0; i < at.count; i++) {
      const p = on3D([at.getX(i), at.getY(i)]);
      at.setXYZ(i, p.x, p.y, p.z);
    }
    add(
      new THREE.Mesh(
        flat,
        new THREE.MeshBasicMaterial({
          color: 0x18181b,
          opacity: 0.85,
          transparent: true,
          depthTest: false,
          side: THREE.DoubleSide,
        }),
      ),
      202,
    );
    line(round.map(on3D), 0xf97316, THREE.LineLoop);
    // the middle of the side, where the hole is on it
    const middle = (i, x, y) => {
      const h = (spot.high[i] - spot.low[i]) / 2;
      line(
        [-h, h].map(d => point(i ? x : d, i ? d : y, spot.near)),
        0xfdba74,
      );
    };
    if (spot.x === 0) middle(1, 0, 0);
    if (spot.y === 0) middle(0, 0, 0);
    ctx.redraw();
  }

  // ---- moving it

  // the pointer on the plane of the surface, from the middle of the side
  function under(e) {
    const piece = spot && pieceOf(spot.part);
    if (!piece) return;
    const r = canvas.getBoundingClientRect(),
      ray = new THREE.Raycaster();
    ray.setFromCamera(
      new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2),
      ctx.camera,
    );
    const plane = new THREE.Plane().setFromNormalAndCoplanarPoint(
      spot.n,
      piece.solid.localToWorld(point(0, 0, spot.near)),
    );
    const at = ray.ray.intersectPlane(plane, new THREE.Vector3());
    if (!at || ray.ray.direction.dot(spot.n) >= 0) return;
    const local = piece.solid.worldToLocal(at.clone());
    return {
      x: local.dot(spot.u) - (spot.low[0] + spot.high[0]) / 2,
      y: local.dot(spot.v) - (spot.low[1] + spot.high[1]) / 2,
      near: reach(at),
    };
  }
  function grabs(e) {
    const at = !busy && !apply.disabled && under(e),
      { width, height } = measures();
    if (!at) return;
    const size = turned() ? [height, width] : [width, height];
    return [at.x - spot.x, at.y - spot.y].every((d, i) => Math.abs(d) < Math.max(size[i] / 2, at.near))
      ? at
      : undefined;
  }
  // before the camera's controls, which would turn the model
  canvas.addEventListener(
    'pointerdown',
    e => {
      const at = on && e.button === 0 && !e.ctrlKey && grabs(e);
      if (!at) return;
      e.stopImmediatePropagation();
      canvas.setPointerCapture(e.pointerId);
      dragging = { x: at.x - spot.x, y: at.y - spot.y };
    },
    true,
  );
  canvas.addEventListener(
    'pointermove',
    e => {
      if (!on) return;
      if (dragging) {
        e.stopImmediatePropagation();
        const at = under(e);
        if (at) move(at.x - dragging.x, at.y - dragging.y, at.near / 2);
      } else if (!e.buttons && over !== !!grabs(e)) {
        over = !over;
        canvas.style.cursor = over ? 'move' : 'crosshair';
      }
    },
    true,
  );
  for (const end of ['pointerup', 'pointercancel'])
    canvas.addEventListener(
      end,
      e => {
        if (!dragging) return;
        e.stopImmediatePropagation();
        dragging = undefined;
      },
      true,
    );

  // ---- the mode

  function clear(
    text = ctx.knows()
      ? idle
      : "Restart letcad, then reload: the one running is older than this page and can't cut holes yet",
    bad = !ctx.knows(),
  ) {
    turn++;
    spot = dragging = undefined;
    erase();
    tell(text, bad);
    apply.disabled = true;
  }

  function shape() {
    const k = kind();
    field.width.closest('label').firstChild.textContent = k === 'circle' ? 'Ø ' : '';
    field.width.closest('label').hidden = !['circle', 'slot', 'rectangle'].includes(k);
    field.height.closest('label').hidden = !['slot', 'rectangle'].includes(k);
    field.screw.hidden = k !== 'screw';
    field.upright.closest('label').hidden = !['slot', 'usbc'].includes(k);
    field.variable.closest('label').hidden = k !== 'circle';
    field.deep.closest('label').hidden = field.depth.value !== 'mm';
    if (spot) draw();
  }

  function start(yes) {
    if (busy) return;
    on = yes;
    button.setAttribute('aria-pressed', on);
    bar.hidden = !on;
    canvas.style.cursor = on ? 'crosshair' : '';
    over = false;
    clear();
    if (!on) return;
    shape();
    ctx.entered();
  }
  button.onclick = () => start(!on);
  bar.querySelector('[data-cancel]').onclick = () => start(false);
  field.variable.checked = localStorage.getItem('code2cad.bevel-variable') !== 'no';
  bar.addEventListener('input', e => {
    if (e.target === field.variable)
      return localStorage.setItem('code2cad.bevel-variable', field.variable.checked ? 'yes' : 'no');
    if (!spot || apply.disabled) return shape();
    if (e.target === field.from) write();
    if ([field.x, field.y].includes(e.target) && e.target.value !== '') {
      const from = origin();
      [spot.x, spot.y] = [field.x, field.y].map((f, i) => tidy(Number(f.value) + from[i]));
    }
    shape();
  });

  bar.onsubmit = async e => {
    e.preventDefault();
    if (busy || !spot || apply.disabled) return;
    const { width, height } = measures(),
      from = origin(),
      deep = depth();
    if (!(width > 0 && height > 0)) return tell('Give a size above 0 mm', true);
    if (kind() === 'slot' && width <= height)
      return tell('A slot is longer than it is wide, tick Upright to turn it', true);
    if (!deep) return tell('Give a depth above 0 mm', true);
    busy = apply.disabled = true;
    const problem = await ctx.apply(ctx.owner(spot.part), {
      kind: kind(),
      side: spot.side,
      from: field.from.value,
      x: tidy(spot.x - from[0]),
      y: tidy(spot.y - from[1]),
      width,
      height,
      screw: kind() === 'screw' ? Number(field.screw.value) : undefined,
      upright: turned(),
      variable: field.variable.checked,
      ...deep,
    });
    busy = false;
    apply.disabled = !problem;
    problem ? tell(problem, true) : tell(idle); // its outline stays until then
  };
  addEventListener(
    'keydown',
    e => {
      if (!on) return;
      if (e.key === 'Escape') {
        e.stopImmediatePropagation();
        start(false);
      } else if (e.key === 'Enter' && spot && !ctx.keepsEnter(e)) {
        e.preventDefault();
        bar.requestSubmit();
      }
    },
    true,
  );

  return {
    on: () => on,
    click(found) {
      if (busy) return;
      if (!ctx.knows() || !found) return clear();
      place(found);
    },
    // another model is on screen
    model() {
      drawn = [];
      if (on && spot) clear(apply.disabled ? idle : 'The model changed, click the surface again');
    },
    stop: () => on && start(false),
    axes: axesOf, // for pulling a face
  };
}
