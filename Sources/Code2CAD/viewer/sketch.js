// The instant preview: the model's Shapes tree, as the builder describes it without OpenCascade, drawn
// on the GPU as signed distance functions. A slider drag shows here at once; the exact model replaces it.
//
// Each part is a box with a shader of its own, which is many times faster than one shader for all of them.
// A part becomes GLSL with its numbers in a uniform array, so its shader is compiled again only when the part
// changes shape (an operation more or less), not when a size changes. Parts made the same way share one.

import * as THREE from 'three';

// ---- the tree to GLSL, kept free of three.js so it can be checked on its own

// a rigid move as 3 rows of [rotation | translation]
const identity = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];
function compose(a, b) {  // a after b
  const m = [];
  for (let i = 0; i < 3; i++) {
    for (let j = 0; j < 3; j++) m[i * 4 + j] = a[i * 4] * b[j] + a[i * 4 + 1] * b[4 + j] + a[i * 4 + 2] * b[8 + j];
    m[i * 4 + 3] = a[i * 4] * b[3] + a[i * 4 + 1] * b[7] + a[i * 4 + 2] * b[11] + a[i * 4 + 3];
  }
  return m;
}
function invert(m) {  // a rotation's inverse is its transpose
  const r = [m[0], m[4], m[8], m[1], m[5], m[9], m[2], m[6], m[10]];
  const t = [m[3], m[7], m[11]];
  const out = [];
  for (let i = 0; i < 3; i++) {
    out.push(r[i * 3], r[i * 3 + 1], r[i * 3 + 2], -(r[i * 3] * t[0] + r[i * 3 + 1] * t[1] + r[i * 3 + 2] * t[2]));
  }
  return out;
}

const sides = { top: [2, 1], bottom: [2, -1], back: [1, 1], front: [1, -1], right: [0, 1], left: [0, -1] };

// looks(part) => { clear }: parts with some transparency go in a second, see-through pass
export function compile(root) {
  const numbers = [];
  const functions = [];
  const num = v => {
    const i = numbers.push(Number.isFinite(v) ? v : 0) - 1;
    return `U[${i >> 2}].${'xyzw'[i & 3]}`;
  };
  // a move takes three whole vec4s, so it reads as rows
  const move = (m, point = 'p') => {
    while (numbers.length % 4) numbers.push(0);
    const k = numbers.length >> 2;
    numbers.push(...m);
    return `xf(${k}, ${point})`;
  };
  // numbers a shader function reads by itself, from a whole vec4 on: where they start
  const list = values => {
    while (numbers.length % 4) numbers.push(0);
    const k = numbers.length >> 2;
    numbers.push(...values);
    while (numbers.length % 4) numbers.push(0);
    return k;
  };
  // the rectangle around outlines: lowest x and y, highest x and y
  const around = outlines => {
    const x = outlines.flatMap(o => o.filter((_, i) => i % 2 === 0)), y = outlines.flatMap(o => o.filter((_, i) => i % 2));
    return [Math.min(...x), Math.min(...y), Math.max(...x), Math.max(...y)];
  };
  const shared = new Map();
  let count = 0;
  // every node is a function of the point in the world, returning the distance to it
  function node(n, frame) {
    const name = `n${count++}`;
    let body;
    const local = () => move(invert(frame));
    switch (n.op) {
      case 'box': {
        const [w, d, h] = n.size, [rv, rt, rb] = n.round ?? [0, 0, 0];
        body = `return sdBox(${local()}, vec3(${num(w)}, ${num(d)}, ${num(h)}), vec3(${num(rv)}, ${num(rt)}, ${num(rb)}));`;
        break;
      }
      case 'cylinder': {
        const [, rt, rb] = n.round ?? [0, 0, 0];
        body = `return sdCylinder(${local()}, ${num(n.r)}, ${num(n.h)}, ${num(rt)}, ${num(rb)});`;
        break;
      }
      case 'cone':
        body = `return sdCone(${local()}, ${num(n.r1)}, ${num(n.r2)}, ${num(n.h)});`;
        break;
      case 'sphere':
        body = `return length(${local()}) - ${num(n.r)};`;
        break;
      case 'slot':
        body = `return sdSlot(${local()}, ${num(n.length)}, ${num(n.width)}, ${num(n.h)});`;
        break;
      case 'extrude':
        body = `vec3 q = ${local()};\n  float far = beyond(q, ${list(around([n.points]))}, 0.0, ${num(n.h)});\n` +
          `  return far > 0.5 ? far : extrude(sdOutline(q.xy, ${list(n.points)}, ${n.points.length / 2}), q.z, ${num(n.h)}, 0.0, 0.0);`;
        break;
      case 'revolve': {
        // the half section measured in the plane through the axis; a part turn is cut by a wedge
        const x = n.points.filter((_, i) => i % 2 === 0), y = n.points.filter((_, i) => i % 2);
        const reach = Math.max(...x.map(Math.abs));
        const a = Math.min(n.degrees, 360) * Math.PI / 180;
        body = `vec3 q = ${local()};\n  float far = beyond(q, ${list([-reach, -reach, reach, reach])}, ${num(Math.min(...y))}, ${num(Math.max(...y))});\n` +
          `  if (far > 0.5) return far;\n` +
          `  float d = sdOutline(vec2(length(q.xy), q.z), ${list(n.points)}, ${n.points.length / 2});\n` +
          (a < 2 * Math.PI - 1e-6 ? `  return max(d, wedge(q.xy, ${num(Math.cos(a))}, ${num(Math.sin(a))}, ${num(a > Math.PI ? 1 : 0)}));` : '  return d;');
        break;
      }
      case 'loft': {
        // the heights, then each outline; the distance is made shorter by how much the sides lean, so a ray can't step through
        const z = list(n.z), first = n.points.map(list)[0], count = n.points[0].length / 2;
        let lean = 0;
        for (let s = 1; s < n.z.length; s++) {
          for (let i = 0; i < count * 2; i += 2) {
            const [a, b] = [n.points[s - 1], n.points[s]];
            lean = Math.max(lean, Math.hypot(b[i] - a[i], b[i + 1] - a[i + 1]) / Math.max(n.z[s] - n.z[s - 1], 1e-6));
          }
        }
        body = `vec3 q = ${local()};\n  float far = beyond(q, ${list(around(n.points))}, ${num(n.z[0])}, ${num(n.z.at(-1))});\n` +
          `  return far > 0.5 ? far : sdLoft(q, ${z}, ${n.z.length}, ${first}, ${count}) * ${num(1 / Math.hypot(1, lean))};`;
        break;
      }
      case 'cable': {
        const points = [];
        for (let i = 0; i < n.points.length; i += 3) points.push(n.points[i], n.points[i + 1], n.points[i + 2], 0);
        body = `return sdCable(${local()}, ${list(points)}, ${points.length / 4}, ${num(n.r)});`;
        break;
      }
      case 'once': {
        // one function however many parts are made from it, as long as it's in the same place
        const key = `${n.id} ${frame.join(' ')}`;
        if (!shared.has(key)) shared.set(key, node(n.child, frame));
        body = `return ${shared.get(key)}(p);`;
        break;
      }
      case 'opaque': {
        const [x0, y0, z0, x1, y1, z1] = n.box;
        const m = compose(frame, [1, 0, 0, (x0 + x1) / 2, 0, 1, 0, (y0 + y1) / 2, 0, 0, 1, z0]);
        body = `return sdBox(${move(invert(m))}, vec3(${num(x1 - x0)}, ${num(y1 - y0)}, ${num(z1 - z0)}), vec3(0.0));`;
        break;
      }
      case 'place':
        return node(n.child, compose(frame, n.m));
      case 'union': {
        const kids = n.children.map(c => node(c, frame));
        if (!kids.length) body = 'return 1e5;';
        else body = `float d = ${kids[0]}(p);\n` + kids.slice(1).map(k => `  d = min(d, ${k}(p));\n`).join('') + '  return d;';
        break;
      }
      case 'subtract': {
        const a = node(n.a, frame), b = node(n.b, frame);
        body = `float d = ${a}(p); return d > 0.5 ? d : max(d, -${b}(p));`;  // far from a, b can't matter
        break;
      }
      case 'intersect': {
        const a = node(n.a, frame), b = node(n.b, frame);
        body = `float d = ${a}(p); return d > 0.5 ? d : max(d, ${b}(p));`;
        break;
      }
      case 'shell': {
        // the inside is the solid made smaller by the wall; on an open side it goes on out through that side,
        // taken as it is a little inside, where the walls are upright
        const child = node(n.child, frame);
        const [x0, y0, z0, x1, y1, z1] = n.box ?? [0, 0, 0, 0, 0, 0];
        const lo = [x0, y0, z0], hi = [x1, y1, z1];
        let clamp = '';
        for (const side of n.open ?? []) {
          const [axis, sign] = sides[side];
          const c = 'xyz'[axis];
          const middle = (lo[axis] + hi[axis]) / 2;
          if (sign > 0) clamp += `  q.${c} = min(q.${c}, ${num(Math.max(middle, hi[axis] - 1.5 * n.wall))});\n`;
          else clamp += `  q.${c} = max(q.${c}, ${num(Math.min(middle, lo[axis] + 1.5 * n.wall))});\n`;
        }
        const inside = clamp ? move(frame, 'q') : 'p';
        body = `float d = ${child}(p);\n` + (clamp ? `  vec3 q = ${local()};\n${clamp}` : '') +
          `  return max(d, -(${child}(${inside}) + ${num(n.wall)}));`;
        break;
      }
      default:
        body = 'return 1e5;';
    }
    functions.push(`float ${name}(vec3 p) {\n  ${body}\n}`);
    return name;
  }

  const main = node(root, identity);
  while (numbers.length % 4 || numbers.length === 0) numbers.push(0);
  return { source: `${functions.join('\n')}\nfloat shape(vec3 p) { return ${main}(p); }`, numbers: new Float32Array(numbers) };
}

// ---- the shader

const library = /* glsl */ `
vec3 xf(int k, vec3 p) { return vec3(dot(U[k].xyz, p) + U[k].w, dot(U[k + 1].xyz, p) + U[k + 1].w, dot(U[k + 2].xyz, p) + U[k + 2].w); }
float dot2(vec2 v) { return dot(v, v); }

// a flat outline at height 0 to h, its top and bottom edges rounded by rt and rb
float extrude(float d2, float z, float h, float rt, float rb) {
  float r = z > h * 0.5 ? rt : rb;
  vec2 w = vec2(d2 + r, abs(z - h * 0.5) - h * 0.5 + r);
  return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - r;
}
// size: width, depth, height; round: upright edges, top edges, bottom edges
float sdBox(vec3 q, vec3 size, vec3 round) {
  vec2 d = abs(q.xy) - (size.xy * 0.5 - round.x);
  float d2 = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - round.x;
  return extrude(d2, q.z, size.z, round.y, round.z);
}
float sdCylinder(vec3 q, float r, float h, float rt, float rb) { return extrude(length(q.xy) - r, q.z, h, rt, rb); }
float sdSlot(vec3 q, float len, float width, float h) {
  return extrude(length(vec2(max(abs(q.x) - (len - width) * 0.5, 0.0), q.y)) - width * 0.5, q.z, h, 0.0, 0.0);
}
float sdCone(vec3 p, float r1, float r2, float h) {
  float hh = h * 0.5;
  vec2 q = vec2(length(p.xy), p.z - hh);
  vec2 k1 = vec2(r2, hh), k2 = vec2(r2 - r1, h);
  vec2 ca = vec2(q.x - min(q.x, q.y < 0.0 ? r1 : r2), abs(q.y) - hh);
  vec2 cb = q - k1 + k2 * clamp(dot(k1 - q, k2) / dot2(k2), 0.0, 1.0);
  float s = (cb.x < 0.0 && ca.y < 0.0) ? -1.0 : 1.0;
  return s * sqrt(min(dot2(ca), dot2(cb)));
}
// outlines are two points to a vec4; a loft's two nearest outlines are mixed
vec2 corner(int k, int i) { vec4 v = U[k + (i >> 1)]; return (i & 1) == 0 ? v.xy : v.zw; }
float sdOutline(vec2 p, int a, int b, float t, int n) {
  vec2 before = mix(corner(a, n - 1), corner(b, n - 1), t);
  float d = 1e10, s = 1.0;
  for (int i = 0; i < n; i++) {
    vec2 at = mix(corner(a, i), corner(b, i), t);
    vec2 e = before - at, w = p - at;
    d = min(d, dot2(w - e * clamp(dot(w, e) / max(dot2(e), 1e-12), 0.0, 1.0)));
    bvec3 c = bvec3(p.y >= at.y, p.y < before.y, e.x * w.y > e.y * w.x);
    if (all(c) || all(not(c))) s = -s;
    before = at;
  }
  return s * sqrt(d);
}
float sdOutline(vec2 p, int k, int n) { return sdOutline(p, k, k, 0.0, n); }
float sdLoft(vec3 q, int heights, int sections, int k, int n) {
  int each = (n + 1) / 2, s = 0;
  float low = U[heights].x, high = low, from = low;
  for (int i = 1; i < sections; i++) {
    high = U[heights + (i >> 2)][i & 3];
    if (i == sections - 1 || q.z < high) { s = i - 1; break; }
    from = high;
  }
  float t = clamp((q.z - from) / max(high - from, 1e-6), 0.0, 1.0);
  int last = sections - 1;
  float top = U[heights + (last >> 2)][last & 3];
  float d2 = sdOutline(q.xy, k + s * each, k + (s + 1) * each, t, n);
  return extrude(d2, q.z - low, top - low, 0.0, 0.0);
}
// a tube of radius r, round at the corners and flat at both ends
float sdCable(vec3 p, int k, int n, float r) {
  float d = 1e10;
  for (int i = 1; i < n; i++) {
    vec3 a = U[k + i - 1].xyz, e = U[k + i].xyz - a, w = p - a;
    float l = length(e), t = dot(w, e) / max(l, 1e-6);
    float past = max(i == 1 ? -t : -1e10, i == n - 1 ? t - l : -1e10);
    float side = length(w - e / max(l, 1e-6) * (past > 0.0 ? t : clamp(t, 0.0, l))) - r;
    d = min(d, past > 0.0 ? length(vec2(max(side, 0.0), past)) : max(side, past));
  }
  return d;
}
// outside the turn from +X counterclockwise to the angle whose cosine and sine are c and s; never more than the true distance
float wedge(vec2 p, float c, float s, float wide) {
  float start = -p.y, end = p.y * c - p.x * s;
  return wide > 0.5 ? min(start, end) : max(start, end);
}
// at least how far outside an outline's rectangle and its heights: from there its sides needn't be measured
float beyond(vec3 q, int k, float low, float high) {
  vec4 r = U[k];
  return max(max(max(r.x - q.x, q.x - r.z), max(r.y - q.y, q.y - r.w)), max(low - q.z, q.z - high));
}
// the cut: three.js keeps what is on the plane's positive side, so does this
float clipped(float d, vec3 p) { return uClipOn > 0.5 ? max(d, -(dot(uClip.xyz, p) + uClip.w)) : d; }
`;

const vertexShader = /* glsl */ `
out vec3 vWorld;
void main() {
  vec4 world = modelMatrix * vec4(position, 1.0);
  vWorld = world.xyz;
  gl_Position = projectionMatrix * viewMatrix * world;
}`;

function fragmentShader(compiled) {
  return /* glsl */ `
precision highp float;
uniform vec4 U[${compiled.numbers.length / 4}];
uniform vec3 uOffset, uMin, uMax;  // where the part is moved to, and the box around it before that
uniform vec4 uColor;               // linear, and how opaque
uniform vec4 uClip;
uniform float uClipOn;
uniform mat4 uProjection;
uniform vec3 uLight;               // towards the lamp
in vec3 vWorld;
out highp vec4 fragColor;
${library}
${compiled.source}

float distanceTo(vec3 p) { return clipped(shape(p - uOffset), p); }

// where the ray is inside the part's box
vec2 box(vec3 ro, vec3 rd) {
  vec3 inv = 1.0 / rd;
  vec3 a = (uMin + uOffset - ro) * inv, b = (uMax + uOffset - ro) * inv;
  vec3 lo = min(a, b), hi = max(a, b);
  return vec2(max(max(lo.x, lo.y), max(lo.z, 0.0)), min(min(hi.x, hi.y), hi.z));
}

// the distance along the ray to the surface, or -1
float march(vec3 ro, vec3 rd) {
  vec2 span = box(ro, rd);
  float t = span.x, d = 1e5;
  for (int i = 0; i < 256 && t < span.y; i++) {
    d = distanceTo(ro + rd * t);
    if (abs(d) < max(0.0004 * t, 0.002)) return t;
    t += d;
  }
  return t < span.y && d < 0.004 * t ? t : -1.0;  // along a face, out of steps but on it
}

vec3 normalAt(vec3 p, float t) {
  float h = max(0.0005 * t, 0.002);
  vec3 n = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 k = vec3(i == 0 || i == 3 ? 1.0 : -1.0, i == 2 || i == 3 ? 1.0 : -1.0, i == 1 || i == 3 ? 1.0 : -1.0);
    n += k * distanceTo(p + k * h);
  }
  return normalize(n);
}

// close to the viewer's MeshStandardMaterial under its hemisphere light and the lamp on the camera
vec3 shade(vec3 p, vec3 n, vec3 rd, vec3 albedo) {
  if (dot(n, rd) > 0.0) n = -n;
  float sky = 0.5 * n.y + 0.5;
  vec3 hemi = mix(vec3(0.247, 0.275, 0.351), vec3(1.0), sky) * 2.0;
  float lambert = max(dot(n, uLight), 0.0) * 2.2;
  vec3 h = normalize(uLight - rd);
  float spec = pow(max(dot(n, h), 0.0), 24.0) * 0.12 * lambert;
  return albedo * (hemi + lambert) / 3.14159265 + spec;
}

float depthOf(vec3 p) {
  vec4 clip = uProjection * viewMatrix * vec4(p, 1.0);
  return clip.z / clip.w * 0.5 + 0.5;
}

void main() {
  vec3 ro = cameraPosition;
  vec3 rd = normalize(vWorld - ro);
  float t = march(ro, rd);
  if (t < 0.0) discard;
  vec3 p = ro + rd * t;
  vec3 albedo = uColor.rgb;
  // a face made by the cut is flat and a little darker, as on the meshes
  if (uClipOn > 0.5 && abs(dot(uClip.xyz, p) + uClip.w) < max(0.001 * t, 0.004)) albedo *= 0.75;
  fragColor = linearToOutputTexel(vec4(shade(p, normalAt(p, t), rd, albedo), uColor.a));
  gl_FragDepth = depthOf(p);
}`;
}

// ---- in the scene

export class SketchView {
  constructor(scene, maxUniforms = 1024) {
    this.maxUniforms = maxUniforms;
    this.group = new THREE.Group();
    this.pieces = new Map();  // by part name
    this.shared = { uClip: { value: new THREE.Vector4() }, uClipOn: { value: 0 }, uProjection: { value: new THREE.Matrix4() }, uLight: { value: new THREE.Vector3(0, 0, 1) } };
    scene.add(this.group);
  }

  piece(name) {
    if (this.pieces.has(name)) return this.pieces.get(name);
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), new THREE.ShaderMaterial({
      glslVersion: THREE.GLSL3, side: THREE.BackSide, depthWrite: true,
      uniforms: {
        U: { value: new Float32Array(4) }, uOffset: { value: new THREE.Vector3() }, uMin: { value: new THREE.Vector3() }, uMax: { value: new THREE.Vector3() },
        uColor: { value: new THREE.Vector4() }, ...this.shared,
      },
      vertexShader, fragmentShader: 'void main() {}',
    }));
    mesh.frustumCulled = false;
    mesh.renderOrder = 50;
    mesh.onBeforeRender = (renderer, scene, camera) => {
      this.shared.uProjection.value.copy(camera.projectionMatrix);
      if (this.lamp) this.shared.uLight.value.copy(this.lamp.getWorldPosition(new THREE.Vector3())).normalize();
    };
    this.pieces.set(name, mesh);
    this.group.add(mesh);
    return mesh;
  }

  // tree: the builder's answer; looks: (part) => { color, clear, visible, offset: [x, y, z] }; clip: a THREE.Plane or null.
  // Returns the names of the parts it shows: not the raw OCCTSwift ones or any too big for a shader, whose meshes stay
  show(tree, looks, clip) {
    for (const mesh of this.group.children) mesh.visible = false;
    const names = [];
    for (const part of tree.parts ?? []) {
      if (part.opaque || !part.bounds) continue;
      const compiled = compile(part.node);
      if (compiled.numbers.length / 4 + 24 > this.maxUniforms) continue;
      names.push(part.name);
      const look = looks(part), mesh = this.piece(part.name), material = mesh.material, u = material.uniforms;
      if (!look.visible) continue;
      const shader = fragmentShader(compiled);
      if (shader !== material.fragmentShader) {
        material.fragmentShader = shader;
        material.needsUpdate = true;
      }
      const c = new THREE.Color(look.color), clear = look.clear ?? 0;
      material.transparent = clear > 0;
      u.U.value = compiled.numbers;
      u.uColor.value.set(c.r, c.g, c.b, 1 - clear);
      u.uOffset.value.set(...(look.offset ?? [0, 0, 0]));
      const box = new THREE.Box3(new THREE.Vector3(...part.bounds.slice(0, 3)), new THREE.Vector3(...part.bounds.slice(3))).expandByScalar(0.05);
      u.uMin.value.copy(box.min);
      u.uMax.value.copy(box.max);
      box.getCenter(mesh.position).add(u.uOffset.value);
      box.getSize(mesh.scale);
      mesh.visible = true;
    }
    if (!names.length) return this.hide(), [];
    this.clip(clip);
    this.group.visible = true;
    this.tree = tree;
    return names;
  }

  clip(plane) {
    this.shared.uClipOn.value = plane ? 1 : 0;
    if (plane) this.shared.uClip.value.set(plane.normal.x, plane.normal.y, plane.normal.z, plane.constant);
  }

  hide() {
    this.group.visible = false;
    this.tree = undefined;
  }
}
