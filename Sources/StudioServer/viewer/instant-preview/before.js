// Before and after: while a size is dragged, the outline of the parts as they were, and how the overall size and volume change.
//
// The numbers follow the instant preview: the box around each of its parts, and its volume, added up on the GPU from the same
// distances the preview is drawn with. Both are only used for the difference with the preview of the old sizes, on top of what was
// measured on the old model, so what the preview only comes close to counts for little. Once the new model is built it is measured itself.

import * as THREE from 'three';
import { distances } from './preview.js';
import { edgeLines, widths } from '../view/edges.js';

const linger = 4000; // ms that both stay once the new model is there
const pause = 100; // ms between two measures of the volume, which is read, not watched
const cells = 500_000,
  side = 256; // how finely a volume is measured: about so many cubes in all, at most `side` along x and y

// ---- volumes

// Every pixel adds up a column of cubes, each as full as its middle is deep in the part
const columns = compiled => /* glsl */ `
precision highp float;
uniform vec4 U[${compiled.numbers.length / 4}];
uniform vec3 uLow;
uniform float uCell;
uniform int uDeep;
out highp vec4 fragColor;
${distances}
${compiled.source}
void main() {
  float sum = 0.0;
  for (int i = 0; i < uDeep; i++) {
    float d = shape(uLow + (vec3(gl_FragCoord.xy, float(i) + 0.5)) * uCell) / uCell;
    sum += clamp(0.5 - d, 0.0, 1.0);
    if (d > 2.0) i += int(d - 1.0);  // nothing is nearer
  }
  fragColor = vec4(sum);
}`;

function volumes(renderer) {
  const scene = new THREE.Scene(),
    camera = new THREE.Camera(),
    meshes = new Map(); // by part name
  const target = new THREE.WebGLRenderTarget(side, side, {
    type: THREE.FloatType,
    minFilter: THREE.NearestFilter,
    magFilter: THREE.NearestFilter,
    depthBuffer: false,
  });
  const screen = new THREE.PlaneGeometry(2, 2);
  const inTarget = run => {
    const was = renderer.getRenderTarget();
    renderer.setRenderTarget(target);
    try {
      return run();
    } finally {
      renderer.setRenderTarget(was);
    }
  };

  // in mm³. The shader is compiled beside the page's own work, so the first one comes a little later than the preview
  async function measure({ name, shader, bounds }) {
    let mesh = meshes.get(name);
    if (!mesh) {
      mesh = new THREE.Mesh(
        screen,
        new THREE.ShaderMaterial({
          glslVersion: THREE.GLSL3,
          depthTest: false,
          depthWrite: false,
          vertexShader: 'void main() { gl_Position = vec4(position.xy, 0.0, 1.0); }',
          uniforms: {
            U: { value: null },
            uLow: { value: new THREE.Vector3() },
            uCell: { value: 1 },
            uDeep: { value: 1 },
          },
        }),
      );
      mesh.frustumCulled = false;
      meshes.set(name, mesh);
    }
    const { material } = mesh,
      u = material.uniforms,
      compiled = { source: shader.source, numbers: Float32Array.from(shader.numbers) };
    const low = new THREE.Vector3(...bounds.slice(0, 3)),
      size = new THREE.Vector3(...bounds.slice(3)).sub(low);
    const cell = Math.max(Math.cbrt((size.x * size.y * size.z) / cells), Math.max(size.x, size.y) / (side - 2));
    if (!(cell > 0)) return 0;
    const count = size.clone().divideScalar(cell).ceil().addScalar(1); // half a cube more on every side, a face fills those a little
    u.U.value = compiled.numbers;
    u.uLow.value
      .copy(low)
      .addScaledVector(size, 0.5)
      .addScaledVector(count, -cell / 2);
    u.uCell.value = cell;
    u.uDeep.value = count.z;
    scene.clear();
    scene.add(mesh);
    const code = columns(compiled);
    if (code !== material.fragmentShader) {
      material.fragmentShader = code;
      material.needsUpdate = true;
      await inTarget(() => renderer.compileAsync(scene, camera));
    }
    target.viewport.set(0, 0, count.x, count.y);
    inTarget(() => renderer.render(scene, camera));
    const sums = await renderer.readRenderTargetPixelsAsync(
      target,
      0,
      0,
      count.x,
      count.y,
      new Float32Array(count.x * count.y * 4),
    );
    let sum = 0;
    for (let i = 0; i < sums.length; i += 4) sum += sums[i];
    return sum * cell ** 3;
  }
  return renderer.extensions.has('EXT_color_buffer_float') ? measure : async () => undefined;
}

// ---- the silhouette

// A round side has no edge to draw a line along, so the line around everything comes from a flat picture of the old parts:
// it is where that picture ends. The picture is drawn again only when it is seen from elsewhere, which it isn't while a slider moves
function silhouette(color, opacity) {
  const scene = new THREE.Scene(),
    target = new THREE.WebGLRenderTarget(1, 1, { samples: 4, generateMipmaps: false }),
    size = new THREE.Vector2(),
    clear = new THREE.Color();
  let drawn; // what the picture was drawn for
  const flat = new THREE.MeshBasicMaterial({ color: 0xffffff, side: THREE.DoubleSide });
  const quad = new THREE.Mesh(
    new THREE.PlaneGeometry(2, 2),
    new THREE.ShaderMaterial({
      transparent: true,
      depthTest: false,
      depthWrite: false,
      uniforms: {
        uPicture: { value: target.texture },
        uStep: { value: new THREE.Vector2() },
        uColor: { value: new THREE.Color(color) },
        uOpacity: { value: opacity },
      },
      vertexShader: 'varying vec2 vAt; void main() { vAt = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
      fragmentShader: /* glsl */ `
uniform sampler2D uPicture;
uniform vec2 uStep;
uniform vec3 uColor;
uniform float uOpacity;
varying vec2 vAt;
void main() {
  float low = 1.0, high = 0.0;
  for (int i = 0; i < 4; i++) {
    float a = float(i) * 1.5707963 + 0.7853982, there = texture2D(uPicture, vAt + vec2(cos(a), sin(a)) * uStep).r;
    low = min(low, there);
    high = max(high, there);
  }
  if (high - low < 0.01) discard;
  gl_FragColor = vec4(uColor, uOpacity * (high - low));
  #include <colorspace_fragment>
}`,
    }),
  );
  quad.frustumCulled = false;
  quad.renderOrder = 102;
  quad.onBeforeRender = (renderer, _, camera) => {
    renderer.getDrawingBufferSize(size);
    if (target.width !== size.x || target.height !== size.y) target.setSize(size.x, size.y);
    quad.material.uniforms.uStep.value.setScalar((widths.sharp / 2) * renderer.getPixelRatio()).divide(size);
    const now = [
      size,
      camera.matrixWorld,
      camera.projectionMatrix,
      ...scene.children.map(m => m.visible && m.position),
      ...(flat.clippingPlanes ?? []).map(p => [p.normal, p.constant]),
    ];
    if (drawn === (drawn = JSON.stringify(now))) return;
    const was = renderer.getRenderTarget(),
      alpha = renderer.getClearAlpha();
    renderer.getClearColor(clear);
    renderer.setRenderTarget(target);
    renderer.setClearColor(0x000000, 1);
    renderer.render(scene, camera);
    renderer.setClearColor(clear, alpha);
    renderer.setRenderTarget(was);
  };
  return {
    quad,
    add(geometry) {
      const mesh = new THREE.Mesh(geometry, flat);
      scene.add(mesh);
      return mesh;
    },
    clip(plane) {
      flat.clippingPlanes = plane ? [plane] : null;
    },
    dispose() {
      for (const m of scene.children) m.geometry.dispose();
      flat.dispose();
      target.dispose();
      quad.geometry.dispose();
      quad.material.dispose();
    },
  };
}

// ---- the comparison

const same = (a, b) =>
  a.shader.source === b.shader.source &&
  a.shader.numbers.length === b.shader.numbers.length &&
  a.shader.numbers.every((n, i) => n === b.shader.numbers[i]);
const boxOf = part =>
  new THREE.Box3(new THREE.Vector3(...part.bounds.slice(0, 3)), new THREE.Vector3(...part.bounds.slice(3)));
const round = (n, digits) => String(+n.toFixed(digits));

// ctx: { scene, renderer, redraw(), box, seen(name), at(name) }: the element with the numbers, whether a part is shown now, and where
export function comparing(ctx) {
  const measure = volumes(ctx.renderer),
    root = new THREE.Group();
  const dark = matchMedia('(prefers-color-scheme: dark)');
  ctx.scene.add(root);
  /** @type {any} */
  let before; // the model when the drag began, see start
  let around; // the silhouette of the parts that change
  let timer,
    busy = false,
    again = false;

  function clear() {
    clearTimeout(timer);
    before = undefined;
    for (const { lines } of root.children.map(g => g.userData))
      for (const l of lines) {
        l.geometry.dispose();
        l.material.dispose();
      }
    root.clear();
    if (around) {
      ctx.scene.remove(around.quad);
      around.dispose();
      around = undefined;
    }
    ctx.box.hidden = true;
    ctx.redraw();
  }

  // the model on screen, about to change. ask: gives the preview of it as it is, to tell what the new one changes
  async function start(report, pieces, ask) {
    clear();
    /** @type {any} */
    const mine = (before = { draft: report.draft, parts: new Map() });
    for (const part of report.parts) {
      const piece = pieces.find(p => p.name === part.name);
      if (piece)
        mine.parts.set(part.name, {
          box: piece.box,
          volume: part.volume * 1000,
          lines: piece.lines,
          geometry: piece.solid.geometry,
        });
    }
    const tree = await ask().catch(() => undefined);
    if (before !== mine) return;
    if (tree?.code !== 'built') return clear(); // the code has changed since
    for (const part of tree.parts ?? [])
      if (part.shader && part.bounds && mine.parts.has(part.name)) mine.parts.get(part.name).sketch = part;
    mine.ready = true;
    follow();
  }

  // the preview now shows these parts
  function preview(tree) {
    if (!before) return;
    if (before.settled) return clear(); // another change than the one compared
    before.now = new Map((tree.parts ?? []).map(p => [p.name, p]));
    follow();
  }

  function follow() {
    if (!before?.ready || !before.now) return;
    for (const [name, part] of before.parts) {
      const now = before.now.get(name);
      part.changed = !!part.sketch && !(now && (!now.shader || !now.bounds || same(now, part.sketch))); // without a shader its mesh is still shown
      if (part.changed && !part.outline) part.outline = outline(name, part);
    }
    place();
    count();
  }

  // faint, and fainter still where the new shape is in front
  function outline(name, { lines, geometry }) {
    const color = dark.matches ? 0xffffff : 0x18181b;
    if (!around) ctx.scene.add((around = silhouette(color, 0.4)).quad);
    const group = new THREE.Group(),
      front = edgeLines(lines),
      behind = edgeLines({});
    behind.geometry.dispose();
    behind.geometry = front.geometry;
    behind.visible = front.visible;
    behind.material.depthTest = false;
    front.renderOrder = behind.renderOrder = 102;
    for (const { mesh, opacity } of [
      { mesh: front, opacity: 0.55 },
      { mesh: behind, opacity: 0.22 },
    ]) {
      const u = mesh.material.uniforms;
      u.uOpacity.value = opacity;
      for (const c of [u.uSharp, u.uSmooth]) c.value.set(color);
    }
    group.userData = { name, lines: [front, behind], solid: around.add(geometry) };
    group.add(behind, front);
    root.add(group);
    return group;
  }

  // the volumes of the parts that change, one at a time and then again for the latest sizes
  async function count() {
    if (busy) {
      again = true;
      return;
    }
    busy = true;
    do {
      again = false;
      const mine = before,
        now = mine?.now;
      if (!now || mine.built) break;
      try {
        for (const [name, part] of mine.parts) {
          if (!part.changed) {
            part.estimate = undefined;
            continue;
          }
          part.measured ??= await measure(part.sketch);
          const next = now.has(name) ? await measure(now.get(name)) : 0;
          part.estimate = part.measured > 0 && next !== undefined ? (part.volume * next) / part.measured : undefined;
        }
      } catch {
        /* the graphics are gone, the model's own numbers follow */
      }
      if (before === mine) write();
      await new Promise(r => setTimeout(r, pause));
    } while (again);
    busy = false;
  }

  // the model was built. A draft leaves things out, so it is compared only with a draft
  function built(report, pieces, asShown) {
    if (!before || before.settled || !asShown || report.draft !== before.draft) return;
    before.built = new Map(
      report.parts.flatMap(part => {
        const piece = pieces.find(p => p.name === part.name);
        return piece ? [[part.name, { box: piece.box, volume: part.volume * 1000 }]] : [];
      }),
    );
    before.settled = true;
    write();
    clearTimeout(timer);
    timer = setTimeout(clear, linger);
  }

  // which outlines show, where the parts are and what the cut leaves of them
  function place(plane) {
    if (!before) return;
    if (plane !== undefined) before.plane = plane;
    for (const group of root.children) {
      const { name, lines, solid } = group.userData;
      group.visible = !!before.parts.get(name)?.changed && ctx.seen(name);
      group.position.copy(ctx.at(name));
      solid.visible = group.visible;
      solid.position.copy(group.position);
      for (const l of lines) l.material.clippingPlanes = before.plane ? [before.plane] : null;
    }
    if (around) {
      around.quad.visible = root.children.some(g => g.visible);
      around.clip(before.plane);
    }
    write();
    ctx.redraw();
  }

  // what is shown of the model, together and not pulled apart
  function write() {
    if (!before) return;
    const was = new THREE.Box3(),
      is = new THREE.Box3();
    let volume = 0,
      next = 0,
      known = true;
    for (const [name, part] of before.parts) {
      if (!ctx.seen(name)) continue;
      was.union(part.box);
      volume += part.volume;
      const built = before.built?.get(name),
        sketch = before.now?.get(name);
      if (before.built) {
        if (built) {
          is.union(built.box);
          next += built.volume;
        }
      } else if (!part.changed) {
        is.union(part.box);
        next += part.volume;
      } else {
        if (sketch) {
          const from = boxOf(part.sketch),
            to = boxOf(sketch);
          is.union(
            new THREE.Box3(
              part.box.min.clone().add(to.min).sub(from.min),
              part.box.max.clone().add(to.max).sub(from.max),
            ),
          );
        }
        if (part.estimate === undefined) known = false;
        else next += part.estimate;
      }
    }
    for (const [name, now] of before.built ?? before.now ?? []) {
      // a part that wasn't there
      if (before.parts.has(name) || !ctx.seen(name) || now.ghost || !(now.box ?? now.bounds)) continue;
      is.union(now.box ?? boxOf(now));
      if (now.volume === undefined) known = false;
      else next += now.volume;
    }
    const changes = before.built ? [...before.parts.values()].some(p => p.changed) : root.children.some(g => g.visible);
    ctx.box.hidden = !changes || was.isEmpty() || is.isEmpty();
    if (ctx.box.hidden) return;
    const from = was.getSize(new THREE.Vector3()).toArray(),
      to = is.getSize(new THREE.Vector3()).toArray();
    const size = (sides, other) =>
      sides.flatMap((n, i) => {
        const text = round(n, 1);
        return [
          i ? ' × ' : '',
          text === round(other[i], 1) ? text : Object.assign(document.createElement('b'), { textContent: text }),
        ];
      });
    const digits = Math.max(volume, next) < 10_000 ? 2 : 1,
      more = ((next - volume) / volume) * 100;
    const percent =
      Math.abs(more) < 0.05
        ? 'the same'
        : `${more > 0 ? '+' : '−'}${round(Math.abs(more), Math.abs(more) < 10 ? 1 : 0)}%`;
    const fill = (id, ...content) => ctx.box.querySelector(id).replaceChildren(...content);
    const still = from.every((n, i) => round(n, 1) === round(to[i], 1));
    fill('.size-was', ...(still ? [] : size(from, to)));
    fill('.size-to', still ? '' : '→');
    fill('.size-is', ...size(to, from), ' mm');
    fill('.size-more', still ? 'the same' : '');
    fill('.volume-was', (volume / 1000).toFixed(digits));
    fill('.volume-is', known ? `${before.built ? '' : '≈ '}${(next / 1000).toFixed(digits)} cm³` : '…');
    fill('.volume-more', known ? percent : '');
  }

  return { start, preview, built, place, clear };
}
