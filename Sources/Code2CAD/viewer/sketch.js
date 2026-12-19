// The instant preview: the model's Shapes tree, as the builder describes it without OpenCascade, drawn
// on the GPU as signed distance functions. A slider drag shows here at once; the exact model replaces it.
//
// The tree becomes GLSL with its numbers in a uniform array, so the shader is compiled again only when
// the tree changes shape (a part or an operation more or less), not when a size changes.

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
export function compile(tree, looks = () => ({ clear: 0 })) {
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
  let count = 0;
  // every node is a function of the point in the world, returning distance and part
  function node(n, frame, part) {
    const name = `n${count++}`;
    let body;
    const local = () => move(invert(frame));
    switch (n.op) {
      case 'box': {
        const [w, d, h] = n.size, [rv, rt, rb] = n.round ?? [0, 0, 0];
        body = `return vec2(sdBox(${local()}, vec3(${num(w)}, ${num(d)}, ${num(h)}), vec3(${num(rv)}, ${num(rt)}, ${num(rb)})), ${part}.0);`;
        break;
      }
      case 'cylinder': {
        const [, rt, rb] = n.round ?? [0, 0, 0];
        body = `return vec2(sdCylinder(${local()}, ${num(n.r)}, ${num(n.h)}, ${num(rt)}, ${num(rb)}), ${part}.0);`;
        break;
      }
      case 'cone':
        body = `return vec2(sdCone(${local()}, ${num(n.r1)}, ${num(n.r2)}, ${num(n.h)}), ${part}.0);`;
        break;
      case 'sphere':
        body = `return vec2(length(${local()}) - ${num(n.r)}, ${part}.0);`;
        break;
      case 'slot':
        body = `return vec2(sdSlot(${local()}, ${num(n.length)}, ${num(n.width)}, ${num(n.h)}), ${part}.0);`;
        break;
      case 'opaque': {
        const [x0, y0, z0, x1, y1, z1] = n.box;
        const m = compose(frame, [1, 0, 0, (x0 + x1) / 2, 0, 1, 0, (y0 + y1) / 2, 0, 0, 1, z0]);
        body = `return vec2(sdBox(${move(invert(m))}, vec3(${num(x1 - x0)}, ${num(y1 - y0)}, ${num(z1 - z0)}), vec3(0.0)), ${part}.0);`;
        break;
      }
      case 'place':
        return node(n.child, compose(frame, n.m), part);
      case 'union': {
        const kids = n.children.map(c => node(c, frame, part));
        if (!kids.length) body = 'return vec2(1e5, 0.0);';
        else body = `vec2 d = ${kids[0]}(p);\n` + kids.slice(1).map(k => `  d = opU(d, ${k}(p));\n`).join('') + '  return d;';
        break;
      }
      case 'subtract': {
        const a = node(n.a, frame, part), b = node(n.b, frame, part);
        body = `vec2 d = ${a}(p); return vec2(max(d.x, -${b}(p).x), d.y);`;
        break;
      }
      case 'intersect': {
        const a = node(n.a, frame, part), b = node(n.b, frame, part);
        body = `vec2 d = ${a}(p); return vec2(max(d.x, ${b}(p).x), d.y);`;
        break;
      }
      case 'shell': {
        // the inside is the solid made smaller by the wall; on an open side it goes on out through that side,
        // taken as it is a little inside, where the walls are upright
        const child = node(n.child, frame, part);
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
        body = `vec2 d = ${child}(p);\n` + (clamp ? `  vec3 q = ${local()};\n${clamp}` : '') +
          `  return vec2(max(d.x, -(${child}(${inside}).x + ${num(n.wall)})), d.y);`;
        break;
      }
      default:
        body = 'return vec2(1e5, 0.0);';
    }
    functions.push(`vec2 ${name}(vec3 p) {\n  ${body}\n}`);
    return name;
  }

  const parts = [];
  for (const p of tree.parts ?? []) {
    if (p.opaque) continue;  // a raw OCCTSwift shape: its mesh from the last build stays
    const index = parts.length;
    parts.push({ name: p.name, ghost: p.ghost, color: p.color, bounds: p.bounds, clear: looks(p).clear > 0, fn: node(p.node, identity, index) });
  }
  const call = (p, i) => `${p.fn}(p - Q[${i}].xyz) + vec2(Q[${i}].w, 0.0)`;
  const map = (clear) => {
    const mine = parts.map((p, i) => [p, i]).filter(([p]) => p.clear === clear);
    return `vec2 map${clear ? 'Clear' : 'Solid'}(vec3 p) {\n  vec2 d = vec2(1e5, -1.0);\n` +
      mine.map(([p, i]) => `  d = opU(d, ${call(p, i)});\n`).join('') + '  return clipped(d, p);\n}';
  };
  while (numbers.length % 4 || numbers.length === 0) numbers.push(0);
  const source = `${functions.join('\n')}\n${map(false)}\n${map(true)}`;
  return { source, numbers: new Float32Array(numbers), parts, clear: parts.some(p => p.clear), solids: parts.some(p => !p.clear) };
}

// ---- the shader

const library = /* glsl */ `
vec3 xf(int k, vec3 p) { return vec3(dot(U[k].xyz, p) + U[k].w, dot(U[k + 1].xyz, p) + U[k + 1].w, dot(U[k + 2].xyz, p) + U[k + 2].w); }
vec2 opU(vec2 a, vec2 b) { return a.x < b.x ? a : b; }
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
// the cut: three.js keeps what is on the plane's positive side, so does this
vec2 clipped(vec2 d, vec3 p) { return uClipOn > 0.5 ? vec2(max(d.x, -(dot(uClip.xyz, p) + uClip.w)), d.y) : d; }
`;

const vertexShader = /* glsl */ `
out vec3 vWorld;
void main() {
  vec4 world = modelMatrix * vec4(position, 1.0);
  vWorld = world.xyz;
  gl_Position = projectionMatrix * viewMatrix * world;
}`;

function fragmentShader(compiled, partCount) {
  return /* glsl */ `
precision highp float;
uniform vec4 U[${compiled.numbers.length / 4}];
uniform vec4 Q[${partCount}];   // per part: explode offset, and w: 0 shown, 1e5 hidden
uniform vec4 C[${partCount}];   // per part: colour, linear, and how opaque
uniform vec3 uMin, uMax;        // the box the rays are marched in
uniform vec4 uClip;
uniform float uClipOn;
uniform mat4 uProjection;
uniform vec3 uLight;            // towards the lamp
in vec3 vWorld;
out highp vec4 fragColor;
${library}
${compiled.source}

vec2 box(vec3 ro, vec3 rd) {
  vec3 inv = 1.0 / rd;
  vec3 a = (uMin - ro) * inv, b = (uMax - ro) * inv;
  vec3 lo = min(a, b), hi = max(a, b);
  return vec2(max(max(lo.x, lo.y), lo.z), min(min(hi.x, hi.y), hi.z));
}

// the distance along the ray to the surface, or -1
float march(vec3 ro, vec3 rd, vec2 span, bool clear) {
  float t = max(span.x, 0.0), d = 1e5;
  for (int i = 0; i < 256; i++) {
    d = clear ? mapClear(ro + rd * t).x : mapSolid(ro + rd * t).x;
    if (abs(d) < max(0.0004 * t, 0.002)) return t;
    t += d;
    if (t > span.y) return -1.0;
  }
  return d < 0.004 * t ? t : -1.0;  // along a face, out of steps but on it
}

vec3 normalAt(vec3 p, float t, bool clear) {
  float h = max(0.0005 * t, 0.002);
  const vec2 k = vec2(1.0, -1.0);
  if (clear) return normalize(k.xyy * mapClear(p + k.xyy * h).x + k.yyx * mapClear(p + k.yyx * h).x + k.yxy * mapClear(p + k.yxy * h).x + k.xxx * mapClear(p + k.xxx * h).x);
  return normalize(k.xyy * mapSolid(p + k.xyy * h).x + k.yyx * mapSolid(p + k.yyx * h).x + k.yxy * mapSolid(p + k.yxy * h).x + k.xxx * mapSolid(p + k.xxx * h).x);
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
  vec2 span = box(ro, rd);
  if (span.y < max(span.x, 0.0)) discard;
  vec4 color = vec4(0.0);
  float depth = 1.0;
  float ts = ${compiled.solids ? 'march(ro, rd, span, false)' : '-1.0'};
  if (ts > 0.0) {
    vec3 p = ro + rd * ts;
    int part = int(mapSolid(p).y + 0.5);
    vec3 albedo = C[part].rgb;
    // a face made by the cut is flat and a little darker, as on the meshes
    if (uClipOn > 0.5 && abs(dot(uClip.xyz, p) + uClip.w) < max(0.001 * ts, 0.004)) albedo *= 0.75;
    color = vec4(shade(p, normalAt(p, ts, false), rd, albedo), 1.0);
    depth = depthOf(p);
    span.y = ts;
  }
  // the nearest see-through part, over what is behind it
  float tc = ${compiled.clear ? 'march(ro, rd, span, true)' : '-1.0'};
  if (tc > 0.0) {
    vec3 p = ro + rd * tc;
    int part = int(mapClear(p).y + 0.5);
    float a = C[part].a;
    vec3 g = shade(p, normalAt(p, tc, true), rd, C[part].rgb);
    float alpha = a + color.a * (1.0 - a);
    color = vec4((g * a + color.rgb * color.a * (1.0 - a)) / max(alpha, 1e-4), alpha);
    if (ts < 0.0) depth = depthOf(p);
  }
  if (color.a <= 0.0) discard;
  fragColor = linearToOutputTexel(color);
  gl_FragDepth = depth;
}`;
}

// ---- in the scene

export class SketchView {
  constructor(scene, maxUniforms = 1024) {
    this.maxUniforms = maxUniforms;
    this.mesh = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), new THREE.ShaderMaterial({
      glslVersion: THREE.GLSL3, side: THREE.BackSide, transparent: true, depthWrite: true,
      uniforms: {
        U: { value: new Float32Array(4) }, Q: { value: [] }, C: { value: [] }, uMin: { value: new THREE.Vector3() }, uMax: { value: new THREE.Vector3() },
        uClip: { value: new THREE.Vector4() }, uClipOn: { value: 0 }, uProjection: { value: new THREE.Matrix4() }, uLight: { value: new THREE.Vector3(0, 0, 1) },
      },
      vertexShader, fragmentShader: 'void main() {}',
    }));
    this.mesh.visible = false;
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 50;
    this.mesh.onBeforeRender = (renderer, scene, camera) => {
      const u = this.mesh.material.uniforms;
      u.uProjection.value.copy(camera.projectionMatrix);
      if (this.lamp) u.uLight.value.copy(this.lamp.getWorldPosition(new THREE.Vector3())).normalize();
    };
    this.compiled = undefined;
    scene.add(this.mesh);
  }

  // tree: the builder's answer; looks: (part) => { color, clear, visible, offset: [x, y, z] }; clip: a THREE.Plane or null.
  // Returns the names of the parts it shows, or null when the model is too big for one shader
  show(tree, looks, clip) {
    const compiled = compile(tree, looks);
    if (!compiled.parts.length) return this.hide(), [];
    if (compiled.numbers.length / 4 + 2 * compiled.parts.length + 16 > this.maxUniforms) return this.hide(), null;
    const material = this.mesh.material;
    const shader = fragmentShader(compiled, compiled.parts.length);
    if (shader !== material.fragmentShader) {
      material.fragmentShader = shader;
      material.needsUpdate = true;
    }
    const u = material.uniforms;
    u.U.value = compiled.numbers;
    const box = new THREE.Box3();
    u.Q.value = compiled.parts.map(p => {
      const look = looks(p);
      const offset = new THREE.Vector3(...(look.offset ?? [0, 0, 0]));
      if (look.visible && p.bounds) box.union(new THREE.Box3(new THREE.Vector3(...p.bounds.slice(0, 3)), new THREE.Vector3(...p.bounds.slice(3))).translate(offset));
      return new THREE.Vector4(offset.x, offset.y, offset.z, look.visible ? 0 : 1e5);
    });
    u.C.value = compiled.parts.map(p => {
      const look = looks(p), c = new THREE.Color(look.color);
      return new THREE.Vector4(c.r, c.g, c.b, 1 - (look.clear ?? 0));
    });
    if (box.isEmpty()) return this.hide(), [];
    box.expandByScalar(0.5 + 0.01 * box.getSize(new THREE.Vector3()).length());
    u.uMin.value.copy(box.min);
    u.uMax.value.copy(box.max);
    this.mesh.position.copy(box.getCenter(new THREE.Vector3()));
    this.mesh.scale.copy(box.getSize(new THREE.Vector3()));
    this.clip(clip);
    this.mesh.visible = true;
    this.tree = tree;
    return compiled.parts.map(p => p.name);
  }

  clip(plane) {
    const u = this.mesh.material.uniforms;
    u.uClipOn.value = plane ? 1 : 0;
    if (plane) u.uClip.value.set(plane.normal.x, plane.normal.y, plane.normal.z, plane.constant);
  }

  hide() {
    this.mesh.visible = false;
    this.tree = undefined;
  }
}
