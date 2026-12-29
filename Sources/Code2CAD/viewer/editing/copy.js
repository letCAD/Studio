// Another one of a part: beside it, mirrored, or a pattern of it, whose bar draws the copies on the model until they are
// written in the assembly, as `Post().at(Pattern.corners(50, 30))` (Code2CADEditing's CopyPart).
import * as THREE from 'three';

const up5 = value => Math.ceil(value / 5) * 5;
const tidy = value => String(+value.toFixed(2));
const sizeOf = box => box.getSize(new THREE.Vector3());

// how far to the right a copy goes: beside the part where there is room, else beside the model
export function besides(piece, pieces) {
  const by = up5(sizeOf(piece.box).x + 10),
    there = piece.box.clone().translate(new THREE.Vector3(by, 0, 0));
  if (!pieces.some(p => p.box.intersectsBox(there))) return by;
  return up5(Math.max(...pieces.map(p => p.box.max.x)) + 10 - piece.box.min.x);
}

// whether a part is on both sides of the middle, so that a mirrored one would be in it
export const crosses = (piece, axis) => piece.box.min[axis] < -1e-3 && piece.box.max[axis] > 1e-3;

// ctx: { redraw, pieces(), look(part) gives { look } or { problem }, copy(part, way) gives what is wrong or nothing, entered() }
export function repeating(ctx) {
  const bar = document.getElementById('repeat'),
    say = bar.querySelector('p'),
    apply = bar.querySelector('[type=submit]');
  const field = Object.fromEntries([...bar.querySelectorAll('[name]')].map(f => [f.name, f]));
  let piece,
    look,
    busy = false,
    turn = 0,
    copies = [];

  function tell(text, bad = false) {
    say.textContent = text;
    say.classList.toggle('bad', bad);
  }

  function close() {
    if (busy) return;
    turn++;
    erase();
    piece = undefined;
    bar.hidden = true;
  }

  // gives why it can't be repeated, or nothing
  async function open(name) {
    close();
    const mine = ++turn,
      answer = await ctx.look(name);
    if (mine !== turn) return;
    if (answer.problem) return answer.problem;
    piece = ctx.pieces().find(p => p.name === name);
    if (!piece) return;
    look = answer.look;
    const own = sizeOf(piece.box),
      rest = new THREE.Box3();
    for (const p of ctx.pieces()) if (p !== piece) rest.union(p.box);
    // from where the part is, else in the corners of the others
    const between = axis => {
      const room = rest.isEmpty() ? 0 : Math.floor(sizeOf(rest)[axis] - own[axis]);
      return tidy(room > own[axis] ? room : up5(own[axis] + 10));
    };
    field.width.value = look.width ?? between('x');
    field.depth.value = look.depth ?? between('y');
    field.spacing.value = tidy(up5(own.x + 5));
    ctx.entered();
    bar.hidden = false;
    draw();
    field.kind.focus();
  }

  // where the copies go, as far as that can be told without running the code
  function places() {
    const kind = field.kind.value,
      number = f => (f.value.trim() === '' ? NaN : Number(f.value)),
      middle = piece.box.getCenter(new THREE.Vector3());
    const count = Math.min(number(field.count), 200),
      move = (x, y) => new THREE.Matrix4().makeTranslation(x, y, 0);
    if (kind === 'corners') {
      const [x, y] = [
        ['width', 'x'],
        ['depth', 'y'],
      ].map(([name, axis]) => {
        const typed = number(field[name]),
          given = look[name];
        const now = given === undefined ? 0 : isNaN(given) ? middle[axis] : (Math.sign(middle[axis]) * given) / 2;
        return { now, half: field[name].value === given ? Math.abs(now) : typed / 2 };
      });
      return x.half > 0 && y.half > 0
        ? [
            [-1, -1],
            [1, -1],
            [1, 1],
            [-1, 1],
          ].map(([a, b]) => move(a * x.half - x.now, b * y.half - y.now))
        : [];
    }
    if (!(count >= 2)) return [];
    const each = [...Array(Math.floor(count)).keys()];
    if (kind === 'around') return each.map(i => new THREE.Matrix4().makeRotationZ((2 * Math.PI * i) / count));
    const spacing = number(field.spacing);
    if (!(spacing > 0)) return [];
    return each
      .map(i => (i - (count - 1) / 2) * spacing)
      .map(d => (field.axis.value === 'y' ? move(0, d) : move(d, 0)));
  }

  function erase() {
    for (const c of copies) c.removeFromParent();
    copies[0]?.material.dispose();
    copies = [];
    ctx.redraw();
  }

  function draw() {
    const kind = field.kind.value;
    for (const part of bar.querySelectorAll('[data-for]')) part.hidden = !part.dataset.for.split(' ').includes(kind);
    erase();
    const inMiddle = kind === 'around' && crosses(piece, 'x') && crosses(piece, 'y');
    apply.disabled = inMiddle;
    tell(
      inMiddle
        ? "It's in the middle, so the copies would be in each other. Move it out first"
        : `Repeat ${piece.name.replaceAll(/[-_]/g, ' ')}`,
      inMiddle,
    );
    if (inMiddle) return;
    const material = new THREE.MeshStandardMaterial({
      color: piece.tint,
      roughness: 0.65,
      transparent: true,
      opacity: 0.45,
      depthWrite: false,
    });
    copies = places()
      .filter(at => at.elements.some((e, i) => Math.abs(e - (i % 5 ? 0 : 1)) > 1e-6))
      .map(at => {
        const copy = new THREE.Mesh(piece.solid.geometry, material);
        copy.matrixAutoUpdate = false;
        copy.matrix.copy(at);
        copy.renderOrder = 101;
        copy.raycast = () => {};
        piece.root.add(copy);
        return copy;
      });
    ctx.redraw();
  }

  function way() {
    const { kind, width, depth, count, spacing, axis } = Object.fromEntries(
      Object.entries(field).map(([name, f]) => [name, f.value]),
    );
    return { [kind]: { corners: { width, depth }, row: { count, spacing, axis }, around: { count } }[kind] };
  }

  bar.addEventListener('input', e => {
    if (e.target === field.axis) field.spacing.value = tidy(up5(sizeOf(piece.box)[field.axis.value] + 5));
    draw();
  });
  bar.querySelector('[data-cancel]').onclick = close;
  bar.onsubmit = async e => {
    e.preventDefault();
    if (busy || !piece || apply.disabled) return;
    busy = apply.disabled = true;
    const problem = await ctx.copy(piece.name, way());
    busy = apply.disabled = false;
    if (!piece) return close(); // the model was built meanwhile
    problem ? tell(problem, true) : close();
  };
  addEventListener(
    'keydown',
    e => {
      if (e.key !== 'Escape' || bar.hidden) return;
      e.stopImmediatePropagation();
      close();
    },
    true,
  );

  return {
    open,
    close,
    on: () => !bar.hidden,
    model() {
      copies = [];
      piece = undefined;
      close();
    },
  }; // another model is on screen
}
