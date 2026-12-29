// The instant preview: the model's LetCAD tree, as the builder describes it without OpenCascade, drawn
// on the GPU as signed distance functions. A slider drag shows here at once; the exact model replaces it.
//
// Each part is a box with a shader of its own, which is many times faster than one shader for all of them.
// The server makes each part's GLSL with Code2CADCore's PreviewShader (the Mac app makes Metal of the same tree),
// its numbers in a uniform array, so a shader is compiled again only when the part changes shape, not when a size changes.
//
// The distances to a cone and to an outline (sdCone, sdOutline) are after Inigo Quilez, https://iquilezles.org/articles/distfunctions
// and distfunctions2d, under the MIT licence: see vendor/LICENSE-distance-functions

import * as THREE from 'three';
import { lineColor, strengths, widths } from '../view/edges.js';

// ---- the shader

// how far a point is from each kind of shape, which the source that the server makes of a part calls
export const distances = /* glsl */ `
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
`;

const cutting = /* glsl */ `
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
uniform vec3 uLine;                // the colour of its edges
uniform float uLineWidth, uHeight; // in pixels
uniform vec4 uClip;
uniform float uClipOn;
uniform mat4 uProjection;
uniform vec3 uLight;               // towards the lamp
in vec3 vWorld;
out highp vec4 fragColor;
${distances}${cutting}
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

// how much of the pixel an edge covers: beside a corner, a step along the surface one way leaves it and a step the other
// way doesn't, while on a flat face both stay and on a round one both hardly leave it. The step is a line's width, so
// lines are as wide on screen however far the part is
float edgeAt(vec3 p, vec3 n, float t) {
  float w = uLineWidth * t * 2.0 / (uProjection[1][1] * uHeight);
  p -= uOffset;
  p -= n * shape(p);  // the ray stops a little before the surface
  float here = shape(p), off = 0.0;
  vec3 u = normalize(abs(n.z) < 0.7 ? cross(n, vec3(0.0, 0.0, 1.0)) : cross(n, vec3(1.0, 0.0, 0.0))), v = cross(n, u);
  for (int i = 0; i < 4; i++) {
    float a = float(i) * 0.7853982;
    vec3 step = (u * cos(a) + v * sin(a)) * w;
    off = max(off, abs(0.5 * (shape(p + step) + shape(p - step)) - here));
  }
  return smoothstep(0.15, 0.3, off / w);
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
  bool cut = uClipOn > 0.5 && abs(dot(uClip.xyz, p) + uClip.w) < max(0.001 * t, 0.004);
  if (cut) albedo *= 0.75;
  vec3 n = normalAt(p, t);
  float line = cut ? 0.0 : edgeAt(p, n, t);
  fragColor = linearToOutputTexel(vec4(mix(shade(p, n, rd, albedo), uLine, line), mix(uColor.a, 1.0, line * 0.4)));
  gl_FragDepth = depthOf(p);
}`;
}

// ---- in the scene

export class PreviewView {
  /** @type {THREE.Object3D | undefined} */
  lamp; // the light it is lit by, as the model is

  constructor(scene, maxUniforms = 1024) {
    this.maxUniforms = maxUniforms;
    this.group = new THREE.Group();
    this.pieces = new Map(); // by part name
    this.shared = {
      uClip: { value: new THREE.Vector4() },
      uClipOn: { value: 0 },
      uProjection: { value: new THREE.Matrix4() },
      uLineWidth: { value: 1 },
      uHeight: { value: 1 },
      uLight: { value: new THREE.Vector3(0, 0, 1) },
    };
    scene.add(this.group);
  }

  piece(name) {
    if (this.pieces.has(name)) return this.pieces.get(name);
    const mesh = new THREE.Mesh(
      new THREE.BoxGeometry(1, 1, 1),
      new THREE.ShaderMaterial({
        glslVersion: THREE.GLSL3,
        side: THREE.BackSide,
        depthWrite: true,
        uniforms: {
          U: { value: new Float32Array(4) },
          uOffset: { value: new THREE.Vector3() },
          uMin: { value: new THREE.Vector3() },
          uMax: { value: new THREE.Vector3() },
          uColor: { value: new THREE.Vector4() },
          uLine: { value: new THREE.Color() },
          ...this.shared,
        },
        vertexShader,
        fragmentShader: 'void main() {}',
      }),
    );
    mesh.frustumCulled = false;
    mesh.renderOrder = 50;
    mesh.onBeforeRender = (renderer, scene, camera) => {
      this.shared.uProjection.value.copy(camera.projectionMatrix);
      this.shared.uHeight.value = renderer.domElement.height;
      this.shared.uLineWidth.value = widths.sharp * renderer.getPixelRatio();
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
      if (part.opaque || !part.bounds || !part.shader) continue;
      const compiled = { source: part.shader.source, numbers: Float32Array.from(part.shader.numbers) };
      if (compiled.numbers.length / 4 + 24 > this.maxUniforms) continue;
      names.push(part.name);
      const look = looks(part),
        mesh = this.piece(part.name),
        material = mesh.material,
        u = material.uniforms;
      if (!look.visible) continue;
      const shader = fragmentShader(compiled);
      if (shader !== material.fragmentShader) {
        material.fragmentShader = shader;
        material.needsUpdate = true;
      }
      const c = new THREE.Color(look.color),
        clear = look.clear ?? 0;
      material.transparent = clear > 0;
      u.U.value = compiled.numbers;
      u.uColor.value.set(c.r, c.g, c.b, 1 - clear);
      u.uLine.value.copy(lineColor(c, strengths.sharp));
      u.uOffset.value.set(...(look.offset ?? [0, 0, 0]));
      const box = new THREE.Box3(
        new THREE.Vector3(...part.bounds.slice(0, 3)),
        new THREE.Vector3(...part.bounds.slice(3)),
      ).expandByScalar(0.05);
      u.uMin.value.copy(box.min);
      u.uMax.value.copy(box.max);
      box.getCenter(mesh.position).add(u.uOffset.value);
      box.getSize(mesh.scale);
      mesh.visible = true;
    }
    if (!names.length) return (this.hide(), []);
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
