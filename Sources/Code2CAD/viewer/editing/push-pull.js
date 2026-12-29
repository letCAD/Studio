// Faces pulled out or pushed in on the model: a mode in which a click takes a face, and its arrow or the face itself is dragged.
// What moves it is a number: a size with a name, changed as its slider or its arrow would, or one written in the code. Or the face
// goes alone, and letting go adds an `.extrude` or a `.cut` with its outline to the code of the part (Code2CADCore's PushPullEdit).
import * as THREE from 'three';
import { covers } from '../instant-preview/size-labels.js';
import { describe } from './face.js';

const least = 0.12; // mm a face goes for one more of a number: less, and pulling it would throw the number about
const alone = 'alone';

// ctx: { knows(), camera, renderer, controls, scene, redraw, pieces(), owner(part), twins(part), hit(e), keepsEnter(e), entered(), face(piece, triangle), axes(piece, look),
//        sizing: { model(), state(), find(key, next), busy(), pulls(key), pull(item) }, made(piece, at) gives the line that made it, look(asked) gives PushPullEdit's answer or a text,
//        write(number) as pull, apply(owner, face) gives what is wrong or nothing }
export function pushing(ctx) {
  const canvas = ctx.renderer.domElement,
    button = document.querySelector('[data-push]');
  const bar = document.getElementById('push'),
    say = bar.querySelector('p'),
    apply = bar.querySelector('[type=submit]');
  const { what, amount } = bar.elements,
    unit = amount.parentElement.firstChild;
  let on = false,
    busy = false,
    turn = 0;
  let face; // the one taken: { part, owner, at, out, flat, positions, matrix, all: what may move it, choice, chosen by hand, shift, left, deep, only }
  let again; // where it goes, to take it once the model is built with it
  let drag, over;

  const idle = 'Click a face, then pull it out or push it in';
  const old = "Restart letcad, then reload: the one running is older than this page and can't pull faces yet";
  const words = name => name.replaceAll(/[-_]/g, ' ');
  const mm = value => +value.toFixed(3);
  function tell(text, bad = false) {
    say.textContent = text;
    say.classList.toggle('bad', bad);
  }

  // ---- what is drawn: the face, how far it went, and its arrow

  const group = new THREE.Group(),
    arrow = new THREE.Group(),
    orange = 0xf97316;
  group.matrixAutoUpdate = false;
  ctx.scene.add(group, arrow);
  arrow.visible = false;
  const part = (geometry, y, visible = true) => {
    const mesh = new THREE.Mesh(
      geometry.translate(0, y, 0),
      new THREE.MeshBasicMaterial({ color: orange, depthTest: false, transparent: true, visible }),
    );
    mesh.renderOrder = 212;
    arrow.add(mesh);
  };
  part(new THREE.CylinderGeometry(1.6, 1.6, 34, 12), 17);
  part(new THREE.ConeGeometry(6.5, 16, 20), 42);
  part(new THREE.CylinderGeometry(11, 11, 56, 8), 26, false); // easier to take

  const pixel = at =>
    (2 * ctx.camera.position.distanceTo(at) * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2))) /
    (canvas.clientHeight || 1);
  const inScene = () => ({
    at: face.at.clone().addScaledVector(face.out, face.shift).applyMatrix4(face.matrix),
    out: face.out.clone().transformDirection(face.matrix),
  });

  function wipe(name) {
    for (const o of group.children.filter(o => !name || o.name === name)) {
      group.remove(o);
      o.geometry.dispose();
      o.material.dispose();
    }
  }
  function fill(name, positions, opacity, color = orange) {
    wipe(name);
    const mesh = new THREE.Mesh(
      new THREE.BufferGeometry().setAttribute('position', new THREE.Float32BufferAttribute(positions, 3)),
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
    Object.assign(mesh, { name, renderOrder: 205 });
    group.add(mesh);
  }

  function draw() {
    arrow.visible = !!face?.choice && !busy;
    if (!face) {
      wipe();
      return ctx.redraw();
    }
    group.matrix.copy(face.matrix);
    group.matrixWorldNeedsUpdate = true;
    const { shift, out, positions } = face,
      by = out.clone().multiplyScalar(shift).toArray(),
      moved = positions.map((v, i) => v + by[i % 3]);
    // a round face changes its size as it goes, which only the model itself shows
    if (face.flat || !shift) fill('face', moved, 0.5);
    else wipe('face');
    if (face.choice === alone && shift) fill('body', walls(positions, moved), 0.3, shift > 0 ? orange : 0xdc2626);
    else wipe('body');
    place();
    ctx.redraw();
  }
  function place() {
    if (!arrow.visible) return;
    const { at, out } = inScene();
    arrow.position.copy(at);
    arrow.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), out);
    arrow.scale.setScalar(pixel(at));
  }
  ctx.controls.addEventListener('change', () => on && place());

  // the sides between the face and where it goes
  function walls(a, b) {
    const once = new Map(),
      sides = [];
    for (let i = 0; i < a.length; i += 9)
      for (const [p, q] of [
        [0, 3],
        [3, 6],
        [6, 0],
      ]) {
        const [from, to] = [p, q].map(k => a.slice(i + k, i + k + 3).join());
        if (!once.delete(`${to} ${from}`)) once.set(`${from} ${to}`, [i + p, i + q]);
      }
    for (const [p, q] of once.values())
      sides.push(
        ...a.slice(p, p + 3),
        ...a.slice(q, q + 3),
        ...b.slice(q, q + 3),
        ...a.slice(p, p + 3),
        ...b.slice(q, q + 3),
        ...b.slice(p, p + 3),
      );
    return sides;
  }

  // ---- the face

  const corner = (at, i) => new THREE.Vector3().fromBufferAttribute(at, i);
  function normal(at, f) {
    const [a, b, c] = [0, 1, 2].map(i => corner(at, 3 * f + i));
    return b.sub(a).cross(c.sub(a)).normalize();
  }
  function triangles(piece, faces) {
    const at = piece.solid.geometry.getAttribute('position');
    return faces.flatMap(f => [0, 1, 2].flatMap(i => corner(at, 3 * f + i).toArray()));
  }
  const pieceOf = name => ctx.pieces().find(p => p.name === name);

  function clear(text = ctx.knows() ? idle : old, bad = !ctx.knows()) {
    turn++;
    face = undefined;
    [what.hidden, amount.parentElement.hidden, apply.hidden] = [true, true, true];
    draw();
    tell(text, bad);
  }

  function take(piece, triangle, point) {
    const mine = ++turn,
      at = piece.solid.geometry.getAttribute('position'),
      out = normal(at, triangle),
      faces = ctx.face(piece, triangle);
    const ways = faces.map(f => normal(at, f)).filter(n => n.lengthSq() > 0.5),
      flat = ways.every(n => n.dot(out) > 0.99999);
    piece.solid.updateWorldMatrix(true, false);
    let low = Infinity,
      high = -Infinity;
    for (let i = 0; i < at.count; i++) {
      const d = corner(at, i).dot(out);
      [low, high] = [Math.min(low, d), Math.max(high, d)];
    }
    const positions = triangles(piece, faces);
    // the arrow stands in the middle of a flat face, when that is on it
    const middle = new THREE.Box3().setFromArray(positions).getCenter(new THREE.Vector3());
    const stand = flat && covers(positions, middle.toArray(), out.toArray()) ? middle : point.clone();
    face = {
      part: piece.name,
      owner: ctx.owner(piece.name),
      triangles: new Set(faces),
      at: stand,
      out,
      flat,
      positions,
      matrix: piece.solid.matrixWorld.clone(),
      all: [],
      shift: 0,
      deep: point.dot(out) - low,
    };
    wipe();
    offer();
    draw();
    find(piece, faces, point, mine).catch(() => {
      if (mine === turn) tell("The builder isn't running", true);
    });
  }

  // ---- what moves it

  const wait = ms => new Promise(r => setTimeout(r, ms));
  const measured = new WeakMap(); // what a number changes: how much surface
  function surface(shapes) {
    if (!measured.has(shapes))
      measured.set(
        shapes,
        shapes.reduce((all, { positions: p }) => {
          const [a, b, c] = [0, 1, 2].map(() => new THREE.Vector3());
          for (let i = 0; i + 8 < p.length; i += 9)
            all +=
              b
                .fromArray(p, i + 3)
                .sub(a.fromArray(p, i))
                .cross(c.fromArray(p, i + 6).sub(a))
                .length() / 2;
          return all;
        }, 0),
      );
    return measured.get(shapes);
  }

  // how far the face goes there for one more of the number, by the nearest triangle that it was measured for
  function rateOf(shapes, point) {
    const mine = shapes.find(s => s.name === face.part),
      p = mine?.positions,
      at = point.toArray(),
      out = face.out.toArray();
    if (!mine?.rates || !covers(p, at, out)) return;
    let best,
      near = Infinity;
    const [a, b, c] = [0, 1, 2].map(() => new THREE.Vector3());
    for (let i = 0; i + 8 < p.length; i += 9) {
      const rate = mine.rates[i / 9];
      if (rate === null || rate === undefined) continue;
      a.fromArray(p, i);
      b.fromArray(p, i + 3);
      c.fromArray(p, i + 6);
      const middle = a.clone().add(b).add(c).divideScalar(3),
        way = b.sub(a).cross(c.sub(a)).normalize();
      if (
        way.dot(face.out) < (face.flat ? 0.999 : 0.9) ||
        (face.flat && Math.abs(middle.sub(point).dot(face.out)) > 0.05)
      )
        continue;
      const far = face.flat ? middle.length() : middle.distanceTo(point);
      if (far < near) [near, best] = [far, rate];
    }
    return Math.abs(best) >= least ? best : undefined;
  }

  async function find(piece, faces, point, mine) {
    const still = () => mine === turn;
    tell('Finding what moves this face…');
    const made = await ctx.made(piece, point.toArray());
    if (!still()) return;
    let looked;
    for (;;) {
      // it may be built still
      looked = await ctx.look({ owner: face.owner ?? '', file: made?.file, line: made?.line });
      if (!still()) return;
      if (typeof looked !== 'string' || !looked.startsWith('Wait')) break;
      tell('Waiting for the model to be built…');
      await wait(500);
      if (!still()) return;
    }
    if (typeof looked === 'string') return tell(looked, true);
    face.only = await byItself(piece, faces, looked);
    if (!still()) return;

    const model = ctx.sizing.model().filter(i => ctx.sizing.pulls(i.key));
    const written = looked.numbers.map(n => ({ key: n.key, name: n.name, value: n.text, number: n }));
    // the likely ones first: on the line that made it, and in its struct
    const likely = [...written.filter(i => i.number.near), ...model.filter(i => i.group === face.owner)];
    let left = [...likely, ...model.filter(i => !likely.includes(i)), ...written.filter(i => !likely.includes(i))],
      first,
      refused = 0;
    while (left.length) {
      const state = ctx.sizing.state();
      if (!state || ctx.sizing.busy()) {
        await wait(400);
        if (!still()) return;
        continue;
      }
      const next = left[0],
        result = await ctx.sizing
          .find(
            next.key,
            left.slice(1, 9).map(i => i.key),
          )
          .catch(() => undefined);
      if (!still()) return;
      if (!result && ++refused < 40) {
        await wait(400);
        if (!still()) return;
        continue;
      }
      refused = 0;
      left = left.slice(1);
      const rate = result?.parts && rateOf(result.parts, point);
      if (rate) {
        face.all.push({ ...next, rate, moves: surface(result.parts) });
        // the one that moves the least besides it, and a name before a number
        face.all.sort((a, b) =>
          a.moves > 1.02 * b.moves ? 1 : b.moves > 1.02 * a.moves ? -1 : Number(!!a.number) - Number(!!b.number),
        );
        first ??= performance.now();
      }
      const known =
        (!left.some(i => likely.includes(i)) && face.all.length) || (first && performance.now() - first > 4000);
      if (!face.choice && known) choose(face.all[0]);
      offer();
      if (!face.choice) tell(`Finding what moves this face… ${left.length} to try`);
      // a number is only looked for further away when nothing else moves it
      if (face.all.length && left.every(i => i.number && !i.number.near)) break;
    }
    if (face.choice) return;
    if (face.all.length) choose(face.all[0]);
    else if (face.only && typeof face.only !== 'string') choose(alone);
    else tell(`No size moves this face${face.only ? `, and it can't go alone: ${face.only}` : ''}`, true);
    offer();
  }

  // the face in letCAD's words, or why it can't go alone
  async function byItself(piece, faces, looked) {
    if (!face.owner) return `${words(piece.name)} isn't made by a struct of its own`;
    if (looked.problem) return `the body of ${face.owner} isn't one solid with its modifiers`;
    if (!face.flat) return 'it is round';
    let axes = await ctx.axes(piece, looked.look);
    // it is asked of the program, which may be made just now
    for (
      let i = 0;
      i < 20 && typeof axes === 'string' && !axes.includes('turned') && pieceOf(piece.name) === piece;
      i++
    ) {
      await wait(500);
      axes = await ctx.axes(piece, looked.look);
    }
    if (typeof axes === 'string')
      return axes.includes('turned')
        ? 'its part is turned on the model'
        : "its part's sides aren't known yet, click it again";
    const at = piece.solid.geometry.getAttribute('position'),
      seen = new Set(),
      flat = [];
    const own = p => [axes.x, axes.y, axes.z].map(way => p.dot(way));
    const turned = numbers => {
      const all = [];
      for (let i = 0; i < numbers.length; i += 3) all.push(...own(new THREE.Vector3().fromArray(numbers, i)));
      return all;
    };
    const add = list => {
      const ways = list.map(f => normal(at, f)).filter(n => n.lengthSq() > 0.5);
      for (const f of list) seen.add(f);
      if (ways.length && ways.every(n => n.dot(ways[0]) > 0.99999))
        flat.push({
          normal: own(ways[0]).map(d => (Math.abs(d) < 1e-6 ? 0 : d)),
          positions: turned(triangles(piece, list)),
        });
    };
    add(faces);
    for (let f = 0; f < at.count / 3; f++) if (!seen.has(f)) add(ctx.face(piece, f));
    const box = { min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity] };
    for (let i = 0; i < at.count; i++)
      own(corner(at, i)).forEach((d, k) => {
        box.min[k] = Math.min(box.min[k], d);
        box.max[k] = Math.max(box.max[k], d);
      });
    return describe(flat, box);
  }

  const nameOf = i => (i.number ? `${i.name} ${i.value}, line ${i.number.line + 1}` : i.name);
  // the choices, in the order of how much else they move
  function offer() {
    const cant = typeof face?.only === 'string' ? face.only : undefined;
    const options = [
      ...(face?.all ?? []).map(i => [i.key, nameOf(i)]),
      ...(face?.only ? [[alone, `Only this face${cant ? `: ${cant}` : ''}`, !!cant]] : []),
    ];
    if (JSON.stringify(options) !== what.dataset.options) {
      what.replaceChildren(
        ...options.map(([value, text, disabled]) => Object.assign(new Option(text, value), { disabled })),
      );
      what.dataset.options = JSON.stringify(options);
    }
    what.hidden = !options.length || !face?.choice;
    what.disabled = options.length < 2;
    amount.parentElement.hidden = apply.hidden = !face?.choice;
    if (face?.choice) what.value = face.choice.key ?? alone;
  }

  function choose(choice) {
    [face.choice, face.shift] = [choice, 0];
    offer();
    write();
    explain();
    draw();
  }
  function explain() {
    const { choice, part, owner } = face,
      twins = ctx.twins(part),
      all = choice === alone && twins > 1 ? `. All ${twins} parts made by ${owner} get it` : '';
    if (choice === alone) return tell(`Pull the arrow or the face: only this face moves${all}`);
    const own = surface([{ positions: face.positions }]),
      other =
        Math.abs(Math.abs(choice.rate) - 0.5) < 0.02 && face.flat
          ? ', the other side too'
          : choice.moves > 1.3 * own
            ? ', other faces too'
            : '';
    tell(
      `Pull the arrow or the face: ${choice.number ? `the ${choice.value} on line ${choice.number.line + 1}` : choice.name} changes${other}`,
    );
  }
  // what the field says: the number, or how far the face went
  function write(value) {
    const { choice } = face;
    unit.textContent = choice === alone ? 'By ' : `${choice.name} `;
    amount.value = mm(value ?? (choice === alone ? face.shift : Number(choice.value)));
  }
  what.onchange = () => {
    if (face && !busy) choose(what.value === alone ? alone : face.all.find(i => i.key === what.value));
  };

  // ---- pulling it

  const pullOf = choice => (choice.number ? ctx.write(choice.number) : ctx.sizing.pull(choice));
  function rayAt(e) {
    const r = canvas.getBoundingClientRect(),
      ray = new THREE.Raycaster();
    ray.setFromCamera(
      new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2),
      ctx.camera,
    );
    return ray;
  }
  function grabs(e) {
    if (!face?.choice || busy) return false;
    if (rayAt(e).intersectObjects(arrow.children, false).length) return true;
    const found = ctx.hit(e);
    return found?.piece.name === face.part && face.triangles.has(found.hit.faceIndex);
  }
  // how far out along the face's way the pointer is; seen from straight above, up on the screen is out
  function along(e) {
    const { ray } = rayAt(e),
      { start, out } = drag,
      w = start.clone().sub(ray.origin),
      b = out.dot(ray.direction);
    if (drag.level) return -e.clientY * drag.size;
    return (b * w.dot(ray.direction) - w.dot(out)) / (1 - b * b);
  }

  function begin(e) {
    const { at, out } = inScene(),
      size = pixel(at),
      { choice } = face;
    const pull = choice === alone ? undefined : pullOf(choice);
    if (choice !== alone && !pull) {
      tell('Save the code first, then pull', true);
      return false;
    }
    drag = {
      start: at,
      out,
      size,
      pull,
      level: 1 - out.dot(at.clone().sub(ctx.camera.position).normalize()) ** 2 < 0.03,
    };
    drag.first = along(e);
    drag.value = pull?.from ?? 0;
    return true;
  }
  function follow(e) {
    const { pull, size } = drag,
      rate = face.choice === alone ? 1 : face.choice.rate,
      by = along(e) - drag.first;
    const step = pull?.whole
      ? 1
      : e.shiftKey
        ? 0.1
        : ([0.1, 0.5, 1, 5, 10].find(s => s >= (size * 0.7) / Math.abs(rate)) ?? 10);
    const wanted = +(Math.round(((pull?.from ?? 0) + by / rate) / step) * step).toFixed(6);
    set(wanted);
  }
  // the number or the distance, as far as it goes
  function set(wanted) {
    const { pull } = drag,
      value = pull ? Math.min(pull.max, Math.max(pull.min, wanted)) : Math.max(wanted, -(face.deep - 0.1));
    if (value === drag.value) return;
    drag.value = value;
    pull?.to(value);
    face.shift = pull ? (value - pull.from) * face.choice.rate : value;
    write(value);
    const far = `${mm(Math.abs(face.shift))} mm ${face.shift < 0 ? 'in' : 'out'}`;
    tell(
      value !== wanted
        ? pull
          ? `${far}. ${face.choice.name} stops at ${mm(value)}${value <= 0.01 ? '' : ', the end of its slider'}`
          : `${far}, as deep as the part is`
        : far,
    );
    draw();
  }
  async function finish(keep = true) {
    const { pull, value } = drag,
      moved = value !== (pull?.from ?? 0),
      { part, owner, at, out, shift, choice } = face;
    drag = undefined;
    keep &&= moved;
    if (keep)
      again = { part, at: at.clone().addScaledVector(out, shift), out: out.clone(), choice: choice.key ?? alone };
    if (pull) pull.end(keep);
    if (!keep) {
      face.shift = 0;
      write();
      explain();
      return draw();
    }
    busy = true;
    draw();
    tell(`${mm(Math.abs(shift))} mm ${shift < 0 ? 'in' : 'out'}. ${keys('⌘Z')} puts it back`);
    if (!pull) {
      const problem = await ctx.apply(owner, { ...face?.only, by: mm(shift) });
      if (problem) {
        [busy, again] = [false, undefined];
        if (face) {
          face.shift = 0;
          write();
          draw();
        }
        return tell(problem, true);
      }
    }
  }

  // before the camera's controls, which would turn the model
  canvas.addEventListener(
    'pointerdown',
    e => {
      if (!on || e.button !== 0 || e.ctrlKey || !grabs(e)) return;
      e.stopImmediatePropagation();
      if (begin(e)) canvas.setPointerCapture(e.pointerId);
    },
    true,
  );
  canvas.addEventListener(
    'pointermove',
    e => {
      if (!on) return;
      if (drag) {
        e.stopImmediatePropagation();
        return follow(e);
      }
      if (e.buttons) return;
      if (!over)
        requestAnimationFrame(() => {
          const at = over;
          over = undefined;
          if (on && at && !drag) canvas.style.cursor = grabs(at) ? 'ns-resize' : ctx.hit(at) ? 'pointer' : '';
        });
      over = { clientX: e.clientX, clientY: e.clientY };
    },
    true,
  );
  for (const name of ['pointerup', 'pointercancel'])
    canvas.addEventListener(
      name,
      e => {
        if (!drag) return;
        e.stopImmediatePropagation();
        finish(name === 'pointerup');
      },
      true,
    );

  bar.onsubmit = e => {
    e.preventDefault();
    const wanted = Number(amount.value);
    if (busy || drag || !face?.choice || amount.value === '' || !Number.isFinite(wanted)) return;
    const pull = face.choice === alone ? undefined : pullOf(face.choice);
    if (face.choice !== alone && !pull) return tell('Save the code first, then try again', true);
    if (pull && wanted <= 0 && pull.min > 0) {
      pull.end(false);
      return tell(`${face.choice.name} has to be more than 0`, true);
    }
    drag = { pull, value: pull?.from ?? 0 };
    set(pull?.whole ? Math.round(wanted) : wanted);
    finish();
  };

  // ---- the mode

  function start(yes) {
    if (drag) finish(false);
    on = yes;
    [busy, again] = [false, undefined];
    button.setAttribute('aria-pressed', on);
    bar.hidden = !on;
    canvas.style.cursor = '';
    clear();
    if (on) ctx.entered();
  }
  button.onclick = () => start(!on);
  bar.querySelector('[data-cancel]').onclick = () => start(false);
  addEventListener(
    'keydown',
    e => {
      if (!on) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopImmediatePropagation();
        drag ? finish(false) : start(false);
      } else if (e.key === 'Enter' && face?.choice && !ctx.keepsEnter(e)) {
        e.preventDefault();
        bar.requestSubmit();
      }
    },
    true,
  );

  return {
    on: () => on,
    click(found) {
      if (busy || !ctx.knows()) return;
      if (!found) return clear();
      take(found.piece, found.hit.faceIndex, found.piece.solid.worldToLocal(found.hit.point.clone()));
    },
    // another model is on screen: the same face is taken again, where it went
    model() {
      if (!on || drag) return;
      const was = again ?? (face && { part: face.part, at: face.at, out: face.out });
      if (!was) return;
      const piece = pieceOf(was.part),
        at = piece?.solid.geometry.getAttribute('position');
      const found =
        at &&
        Array.from({ length: at.count / 3 }, (_, f) => f).find(f =>
          covers(
            [0, 1, 2].flatMap(i => corner(at, 3 * f + i).toArray()),
            was.at.toArray(),
            was.out.toArray(),
          ),
        );
      [busy, again] = [false, undefined];
      if (found === undefined) return clear();
      take(piece, found, was.at);
    },
    stop: () => on && start(false),
  };
}
