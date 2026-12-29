// Moves a part by dragging it: a mode in which the pointer slides a part along the surface it took it by, or along one axis by an
// arrow. It stops where the part touches another, or is in line or in the middle with it, and at round numbers. Letting go
// writes it in the code, `.offset(x: 20)` on the part's line in the assembly (Code2CADEditing's MovePart).
import * as THREE from 'three';

const axes = [new THREE.Vector3(1, 0, 0), new THREE.Vector3(0, 1, 0), new THREE.Vector3(0, 0, 1)];
const ways = [
  ['right', 'left'],
  ['back', 'to the front'],
  ['up', 'down'],
]; // as letCAD has them
const colors = [0xe5484d, 0x30a46c, 0x3e8ed0];
const others = [
  [1, 2],
  [0, 2],
  [0, 1],
];
const tidy = value => +value.toFixed(3);

// ctx: { knows(), camera, controls, scene, renderer, redraw, pieces(), hit(e), entered(), look(part) gives how the code moves it or a text,
//        shift(parts, by) shows them moved, apply(part, parts, by) gives what is wrong or nothing }
export function moving(ctx) {
  const canvas = ctx.renderer.domElement,
    button = document.querySelector('[data-move]');
  const bar = document.getElementById('move'),
    say = bar.querySelector('p');
  let on = false;
  let writing = Promise.resolve(); // the last move, into the code
  let chosen; // the name of the part with the arrows
  /** @type {any} */
  let drag; // { part, parts, look, axis or plane, from, box, by, last: the pointer, ended }
  let looks = new Map(); // by part, as the code is now

  const words = name => name.replaceAll(/[-_]/g, ' ');
  const idle = keys('Drag a part to move it, or click it for arrows that move it one way. Hold ⌥ to move it freely');
  function tell(text, bad = false) {
    say.textContent = text;
    say.classList.toggle('bad', bad);
  }
  const boxOf = names =>
    ctx
      .pieces()
      .filter(p => names.includes(p.name))
      .reduce((all, p) => all.union(p.box.clone().translate(p.root.position)), new THREE.Box3());
  // one pixel there, in mm
  const pixel = at =>
    (2 * ctx.camera.position.distanceTo(at) * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2))) /
    (canvas.clientHeight || 1);

  function look(part) {
    if (!looks.has(part))
      looks.set(
        part,
        writing.then(() => ctx.look(part)),
      );
    return looks.get(part);
  }

  // ---- the arrows, on the sides of what moves

  const arrows = new THREE.Group();
  arrows.visible = false;
  ctx.scene.add(arrows);
  for (const [i, axis] of axes.entries()) {
    const arrow = new THREE.Group(),
      color = colors[i];
    const add = (geometry, y, visible = true) => {
      const mesh = new THREE.Mesh(
        geometry.translate(0, y, 0),
        new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true }),
      );
      mesh.renderOrder = 210;
      mesh.material.visible = visible;
      arrow.add(mesh);
    };
    add(new THREE.CylinderGeometry(1.4, 1.4, 36, 12), 24);
    add(new THREE.ConeGeometry(6, 16, 20), 50);
    add(new THREE.CylinderGeometry(10, 10, 58, 8), 31, false); // easier to take
    arrow.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), axis);
    arrow.userData.axis = i;
    arrows.add(arrow);
  }
  function place() {
    const names = drag?.look ? drag.parts : [chosen],
      box = on && chosen ? boxOf(names) : undefined;
    arrows.visible = !!box && !box.isEmpty();
    if (!arrows.visible) return;
    const middle = box.getCenter(new THREE.Vector3());
    for (const [i, arrow] of arrows.children.entries()) {
      arrow.position.copy(middle).setComponent(i, box.max.getComponent(i));
      arrow.scale.setScalar(pixel(arrow.position));
      arrow.visible = !drag?.moves || (drag.axis === undefined ? drag.plane !== i : drag.axis === i);
    }
  }
  ctx.controls.addEventListener('change', () => on && place());

  function choose(part) {
    chosen = part;
    place();
    ctx.redraw();
  }

  // ---- where it stops

  // the flat sides square to an axis: { axis, at, out: 1 or -1 }, the larger ones. Not the strips a curve is meshed with, which are narrow
  const known = new WeakMap();
  function flats(piece) {
    if (known.has(piece)) return known.get(piece);
    const at = piece.solid.geometry.getAttribute('position'),
      found = new Map(),
      [a, b, c] = [0, 1, 2].map(() => new THREE.Vector3());
    for (let f = 0; f < at.count; f += 3) {
      [a, b, c].forEach((v, k) => v.fromBufferAttribute(at, f + k));
      const mean = (a.x + b.x + c.x) / 3,
        spot = [mean, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3];
      const way = b.sub(a).cross(c.sub(a)),
        area = way.length() / 2;
      if (!area) continue;
      const axis = [0, 1, 2].find(i => Math.abs(way.getComponent(i)) > 0.9999 * 2 * area);
      if (axis === undefined) continue;
      const out = Math.sign(way.getComponent(axis)),
        key = [axis, out, Math.round(spot[axis] * 200)].join();
      const side = found.get(key) ?? { axis, out, at: spot[axis], area: 0, box: new THREE.Box3() };
      side.area += area;
      for (let k = 0; k < 3; k++) side.box.expandByPoint(a.fromBufferAttribute(at, f + k));
      found.set(key, side);
    }
    const size = piece.box.getSize(new THREE.Vector3());
    const isWide = s =>
      others[s.axis].every(i => s.box.max.getComponent(i) - s.box.min.getComponent(i) > 0.2 * size.getComponent(i)) &&
      s.area > 0.03 * others[s.axis].reduce((all, i) => all * size.getComponent(i), 1);
    const sides = [...found.values()]
      .filter(isWide)
      .sort((a, b) => b.area - a.area)
      .slice(0, 40);
    known.set(piece, sides);
    return sides;
  }

  // on one axis, every distance at which what moves meets something: { by, at, text, box, round, rank }. round: from the side of a
  // curve, whose mesh is a little smaller than it is
  function stops(axis) {
    const mine = ctx.pieces().filter(p => drag.parts.includes(p.name)),
      found = [];
    const { box } = drag,
      [low, high] = [box.min.getComponent(axis), box.max.getComponent(axis)];
    // where the moving pieces are at the start of the drag
    const start = (p, at) => at + p.root.position.getComponent(axis) - drag.by[axis];
    const mySides = mine.flatMap(p =>
      flats(p)
        .filter(s => s.axis === axis)
        .map(s => ({ ...s, at: start(p, s.at) })),
    );
    const isFlat = (sides, at, out) => sides.some(s => s.out === out && Math.abs(s.at - at) < 0.002);
    const myEnds = [isFlat(mySides, low, -1), isFlat(mySides, high, 1)];
    for (const p of ctx.pieces()) {
      if (drag.parts.includes(p.name)) continue;
      const its = p.box.clone().translate(p.root.position),
        [l, h] = [its.min.getComponent(axis), its.max.getComponent(axis)],
        name = words(p.name);
      const sides = flats(p)
        .filter(s => s.axis === axis)
        .map(s => ({ ...s, at: s.at + p.root.position.getComponent(axis) }));
      const ends = [isFlat(sides, l, -1), isFlat(sides, h, 1)];
      const add = (at, from, text, exact) =>
        found.push({
          by: at - from,
          at,
          text: `${text} ${name}`,
          box: its,
          round: !exact,
          rank: ['centred on', 'against', 'in line with'].indexOf(text),
        });
      add((l + h) / 2, (low + high) / 2, 'centred on', ends[0] && ends[1] && myEnds[0] && myEnds[1]);
      add(l, low, 'in line with', ends[0] && myEnds[0]);
      add(h, high, 'in line with', ends[1] && myEnds[1]);
      // they only touch where they are over or beside each other; also a lid's rim on a cup, or a battery on the floor of its case
      const over = others[axis].every(
        i =>
          its.max.getComponent(i) > box.min.getComponent(i) + drag.by[i] &&
          its.min.getComponent(i) < box.max.getComponent(i) + drag.by[i],
      );
      if (!over) continue;
      add(h, low, 'against', ends[1] && myEnds[0]);
      add(l, high, 'against', ends[0] && myEnds[1]);
      for (const a of sides) for (const b of mySides) if (a.out === -b.out) add(a.at, b.at, 'against', true);
    }
    return found;
  }

  // round numbers in the code: half millimetres, or more when a pixel is more than that
  const stepAt = size => [0.5, 1, 5, 10, 50].find(s => s >= size * 1.5) ?? 100;

  function settle(raw, size, free) {
    const by = [...drag.by],
      met = [];
    for (const axis of drag.free) {
      const now = drag.look.at[axis],
        near = 7 * size;
      if (free) {
        by[axis] = Math.round((now + raw[axis]) * 10) / 10 - now;
        continue;
      }
      const off = s => Math.abs(s.by - raw[axis]),
        close = stops(axis).filter(s => off(s) < near),
        least = Math.min(...close.map(off));
      // of those a pixel or two apart, such as a plug that is centred in its hole or against one side of it, the middle comes first
      const best = close
        .filter(s => off(s) < least + 2 * size)
        .sort((a, b) => a.rank - b.rank || a.round - b.round || off(a) - off(b))[0];
      // slid along the other axis, or not away from where it was; by its arrow it can go a hair further
      if (
        Math.abs(raw[axis]) < near / 2 &&
        (drag.free.length > 1 || !best || Math.abs(best.by - raw[axis]) >= Math.abs(raw[axis]))
      ) {
        by[axis] = 0;
        continue;
      }
      if (best) {
        const exact = now + best.by,
          even = Math.round(exact * 10) / 10;
        by[axis] = tidy(best.round && (best.rank || Math.abs(even - exact) < 0.02) ? even : exact) - now;
        met.push({ ...best, axis });
      } else {
        const step = stepAt(size);
        by[axis] = Math.round((now + raw[axis]) / step) * step - now;
      }
    }
    return { by: by.map(tidy), met };
  }

  // ---- where it meets something: a frame round both, there

  let frames = [];
  function erase() {
    for (const o of frames) {
      ctx.scene.remove(o);
      o.geometry.dispose();
      o.material.dispose();
    }
    frames = [];
  }
  function draw(met) {
    erase();
    const box = drag.box.clone().translate(new THREE.Vector3(...drag.by));
    for (const { axis, at, box: its } of met) {
      const both = box.clone().union(its),
        [i, j] = others[axis];
      const corners = [
        ['min', 'min'],
        ['max', 'min'],
        ['max', 'max'],
        ['min', 'max'],
      ].map(([a, b]) =>
        new THREE.Vector3()
          .setComponent(axis, at)
          .setComponent(i, both[a].getComponent(i))
          .setComponent(j, both[b].getComponent(j)),
      );
      const line = new THREE.LineLoop(
        new THREE.BufferGeometry().setFromPoints(corners),
        new THREE.LineBasicMaterial({ color: 0xf97316, depthTest: false, transparent: true }),
      );
      line.renderOrder = 205;
      ctx.scene.add(line);
      frames.push(line);
    }
  }

  // ---- dragging

  function rayAt(e) {
    const r = canvas.getBoundingClientRect(),
      ray = new THREE.Raycaster();
    ray.setFromCamera(
      new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2),
      ctx.camera,
    );
    return ray;
  }
  const arrowAt = e =>
    arrows.visible
      ? rayAt(e).intersectObjects(
          arrows.children.filter(a => a.visible),
          true,
        )[0]?.object.parent.userData.axis
      : undefined;

  // where the pointer is on the arrow's line or on the plane it slides in
  function pointAt(e) {
    const { ray } = rayAt(e);
    if (drag.axis === undefined)
      return ray.intersectPlane(
        new THREE.Plane().setFromNormalAndCoplanarPoint(axes[drag.plane], drag.origin),
        new THREE.Vector3(),
      );
    const way = axes[drag.axis],
      between = drag.origin.clone().sub(ray.origin),
      b = way.dot(ray.direction),
      rest = 1 - b * b;
    if (rest < 1e-3) return null; // looking along it
    return drag.origin.clone().addScaledVector(way, (b * between.dot(ray.direction) - between.dot(way)) / rest);
  }

  function start(e) {
    const axis = arrowAt(e),
      found = axis === undefined ? ctx.hit(e) : undefined;
    if (axis === undefined && !found) return;
    const part = found?.piece.name ?? chosen;
    let plane, origin;
    if (found) {
      // along the side it was taken by, unless that is seen from too flat
      const out = found.hit.face.normal,
        seen = ctx.camera.position.clone().sub(found.hit.point).normalize();
      const largest = v =>
        [0, 1, 2].reduce((a, i) => (Math.abs(v.getComponent(i)) > Math.abs(v.getComponent(a)) ? i : a), 0);
      plane = largest(out);
      if (Math.abs(seen.getComponent(plane)) < 0.25) plane = largest(seen);
      origin = found.hit.point.clone();
    } else origin = arrows.children[axis].position.clone();
    /** @type {any} */
    const mine = (drag = {
      part,
      axis,
      plane,
      origin,
      free: axis === undefined ? others[plane] : [axis],
      by: [0, 0, 0],
      down: [e.clientX, e.clientY],
    });
    mine.from = pointAt(e);
    if (!mine.from) return (drag = undefined);
    if (part !== chosen) tell(idle);
    choose(part);
    look(part).then(answer => {
      if (drag !== mine) return;
      if (typeof answer === 'string') {
        drag = undefined;
        choose();
        return tell(answer, true);
      }
      Object.assign(mine, { look: answer, parts: [part, ...answer.with] });
      mine.box = boxOf(mine.parts);
      place();
      if (mine.last) follow(mine.last);
      if (mine.ended) end();
    });
    return true;
  }

  const isFar = e => Math.hypot(e.clientX - drag.down[0], e.clientY - drag.down[1]) >= 4;
  function follow(e) {
    drag.last = e;
    if (!drag.look || (!drag.moves && !isFar(e))) return;
    drag.moves = true;
    const at = pointAt(e);
    if (!at) return;
    const { by, met } = settle(at.sub(drag.from).toArray(), pixel(drag.origin), e.altKey);
    drag.by = by;
    ctx.shift(drag.parts, by);
    draw(met);
    place();
    const far = by.flatMap((d, i) => (d ? `${Math.abs(d)} mm ${ways[i][d > 0 ? 0 : 1]}` : []));
    tell(
      `${words(drag.part).replace(/^./, c => c.toUpperCase())}: ${[...(far.length ? far : ['where it was']), ...new Set(met.map(m => m.text))].join(', ')}`,
    );
  }

  async function end(keep = true) {
    const { part, parts, by, moves } = drag;
    drag = undefined;
    erase();
    if (!moves || !keep || by.every(d => !d)) {
      if (parts) ctx.shift(parts, [0, 0, 0]);
      tell(idle);
      place();
      return ctx.redraw();
    }
    looks = new Map();
    const problem = await (writing = ctx.apply(part, parts, by));
    if (problem) ctx.shift(parts, [0, 0, 0]);
    if (!on || drag) return;
    tell(problem ?? `Moved ${words(part)} in the code. ${keys('⌘Z')} puts it back`, !!problem);
    place();
    ctx.redraw();
  }

  // before the camera's controls, which would turn the model
  canvas.addEventListener(
    'pointerdown',
    e => {
      if (!on || e.button !== 0 || e.ctrlKey || !ctx.knows()) return;
      if (drag?.last && isFar(drag.last)) return e.stopImmediatePropagation(); // let go of, but not written yet
      drag = undefined;
      if (!start(e)) return;
      e.stopImmediatePropagation();
      canvas.setPointerCapture(e.pointerId);
    },
    true,
  );
  canvas.addEventListener(
    'pointermove',
    e => {
      if (!on) return;
      if (drag) {
        e.stopImmediatePropagation();
        if (!drag.ended) follow(e);
      } else if (!e.buttons) canvas.style.cursor = arrowAt(e) !== undefined ? 'move' : ctx.hit(e) ? 'grab' : '';
    },
    true,
  );
  for (const name of ['pointerup', 'pointercancel'])
    canvas.addEventListener(
      name,
      e => {
        if (!drag) return;
        e.stopImmediatePropagation();
        if (name === 'pointercancel') return end(false);
        if (drag.look) return end();
        drag.ended = true; // as soon as it is known how the code moves it
      },
      true,
    );

  // ---- the mode

  function turn(yes) {
    if (drag) end(false);
    on = yes;
    button.setAttribute('aria-pressed', on);
    bar.hidden = !on;
    canvas.style.cursor = '';
    looks = new Map();
    choose();
    if (!on) return;
    tell(
      ctx.knows()
        ? idle
        : "Restart letcad, then reload: the one running is older than this page and can't move parts yet",
      !ctx.knows(),
    );
    ctx.entered();
  }
  button.onclick = () => turn(!on);
  bar.querySelector('[data-cancel]').onclick = () => turn(false);
  addEventListener(
    'keydown',
    e => {
      if (!on || e.key !== 'Escape') return;
      e.stopImmediatePropagation();
      drag ? end(false) : turn(false);
    },
    true,
  );

  return {
    on: () => on,
    click(found) {
      if (!found && on) {
        choose();
        if (ctx.knows()) tell(idle);
      }
    }, // beside the parts
    // another model is on screen, or the code changed
    model() {
      looks = new Map();
      if (!on) return;
      if (drag?.look) ctx.shift(drag.parts, drag.by);
      if (chosen && !ctx.pieces().some(p => p.name === chosen)) choose();
      place();
    },
    stop: () => on && turn(false),
  };
}
