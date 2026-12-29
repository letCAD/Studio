// The lines along a part's edges, over its shaded faces, as CAD apps draw them. WebGL draws lines one pixel wide whatever
// is asked, so each piece of a line is a flat strip that the shader turns to the camera and makes as wide as wanted.
// The Mac app does the same in Metal, see EdgeLines.swift there.

import * as THREE from 'three';

export const dark = new THREE.Color(0x10151d),
  light = new THREE.Color(0xf4f4f5);
export const widths = { sharp: 1.3, smooth: 0.8 }; // in points

// the part's own colour, darkened, or lightened when it is too dark for that to show. Opaque, so lines that meet don't darken each other
export function lineColor(tint, strength) {
  const c = new THREE.Color(tint),
    dim = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b < 0.02;
  return c.lerp(dim ? light : dark, dim ? strength * 0.3 : strength);
}
export const strengths = { sharp: 0.96, smooth: 0.5 };

const vertexShader = /* glsl */ `
attribute vec3 from, to;
attribute float smoothEdge;
uniform float uHeight, uSharpWidth, uSmoothWidth, uCap;  // in pixels, uCap 1 to go on for half the width at both ends
uniform vec3 uSharp, uSmooth;
varying vec3 vColor;
#include <clipping_planes_pars_vertex>
void main() {
  vec4 a = modelViewMatrix * vec4(from, 1.0), b = modelViewMatrix * vec4(to, 1.0);
  float near = -0.01;  // an end behind the camera is moved in front of it, along the line
  if (a.z > near && b.z < near) a = mix(a, b, (a.z - near) / (a.z - b.z));
  else if (b.z > near && a.z < near) b = mix(b, a, (b.z - near) / (b.z - a.z));
  vec4 mvPosition = position.y > 0.5 ? b : a;
  vec2 along = b.xy / b.z - a.xy / a.z;
  along = dot(along, along) > 0.0 ? -normalize(along) : vec2(1.0, 0.0);
  float width = smoothEdge > 0.5 ? uSmoothWidth : uSharpWidth;
  float pixel = 2.0 / (projectionMatrix[1][1] * uHeight);  // at a distance of 1
  mvPosition.xy += vec2(-along.y, along.x) * position.x * width * pixel * -mvPosition.z;
  mvPosition.xy += along * (position.y - 0.5) * uCap * width * pixel * -mvPosition.z;
  mvPosition.xyz *= 1.0 - 2.0 * width * pixel;  // a little nearer at the same place on screen, so its own faces don't cover it
  vColor = smoothEdge > 0.5 ? uSmooth : uSharp;
  #include <clipping_planes_vertex>
  gl_Position = projectionMatrix * mvPosition;
}`;

const fragmentShader = /* glsl */ `
uniform float uOpacity;
varying vec3 vColor;
#include <clipping_planes_pars_fragment>
void main() {
  #include <clipping_planes_fragment>
  gl_FragColor = vec4(vColor, uOpacity);
  #include <colorspace_fragment>
}`;

// lines: { sharp, smooth }, each a list of [x, y, z, x, y, z, …] along an edge
export function edgeLines(lines) {
  const from = [],
    to = [],
    smooth = [];
  for (const kind of ['sharp', 'smooth']) {
    for (const line of lines[kind] ?? []) {
      for (let i = 3; i < line.length; i += 3) {
        from.push(line[i - 3], line[i - 2], line[i - 1]);
        to.push(line[i], line[i + 1], line[i + 2]);
        smooth.push(kind === 'smooth' ? 1 : 0);
      }
    }
  }
  const geometry = new THREE.InstancedBufferGeometry();
  geometry.setAttribute(
    'position',
    new THREE.Float32BufferAttribute([-0.5, 0, 0, 0.5, 0, 0, 0.5, 1, 0, -0.5, 1, 0], 3),
  ); // side, end
  geometry.setIndex([0, 1, 2, 0, 2, 3]);
  geometry.setAttribute('from', new THREE.InstancedBufferAttribute(new Float32Array(from), 3));
  geometry.setAttribute('to', new THREE.InstancedBufferAttribute(new Float32Array(to), 3));
  geometry.setAttribute('smoothEdge', new THREE.InstancedBufferAttribute(new Float32Array(smooth), 1));
  geometry.instanceCount = smooth.length;
  const material = new THREE.ShaderMaterial({
    vertexShader,
    fragmentShader,
    clipping: true,
    transparent: true,
    depthWrite: false,
    side: THREE.DoubleSide,
    uniforms: {
      ...THREE.UniformsUtils.clone(THREE.UniformsLib.common),
      clippingPlanes: { value: null },
      uHeight: { value: 1 },
      uSharpWidth: { value: 1 },
      uSmoothWidth: { value: 1 },
      uCap: { value: 0 },
      uOpacity: { value: 1 },
      uSharp: { value: new THREE.Color() },
      uSmooth: { value: new THREE.Color() },
    },
  });
  const mesh = new THREE.Mesh(geometry, material);
  mesh.frustumCulled = false;
  mesh.visible = smooth.length > 0;
  mesh.userData.bold = 1; // how many times as wide
  mesh.onBeforeRender = renderer => {
    const u = material.uniforms,
      scale = renderer.getPixelRatio() * mesh.userData.bold;
    u.uHeight.value = renderer.domElement.height;
    u.uSharpWidth.value = widths.sharp * scale;
    u.uSmoothWidth.value = widths.smooth * scale;
    material.uniformsNeedUpdate = true;
  };
  return mesh;
}

// Edges that are picked or pointed at: a wide line with a white border, so it stands out on a part of any colour, and faint where
// the part hides it. lines: as `sharp` above; order: where it is drawn among the others; over: drawn whole over everything, for
// lines that aren't those of the mesh, as their straight pieces can go under its round faces
export function highlight(lines, { color, width }, order, over = false) {
  const group = new THREE.Group();
  const add = (color, width, step, { hidden = false, opacity = 1 } = {}) => {
    const mesh = edgeLines({ sharp: lines }),
      u = mesh.material.uniforms;
    u.uSharp.value.set(color);
    u.uOpacity.value = opacity;
    u.uCap.value = hidden ? 0 : 1; // pieces that overlap would show on a line that is see-through
    mesh.material.depthTest = !hidden && !over;
    mesh.userData.bold = width / widths.sharp;
    mesh.renderOrder = order + step;
    group.add(mesh);
  };
  if (!over) add(color, width * 0.6, 0, { hidden: true, opacity: 0.5 });
  add(0xffffff, width + 2.5, 0.1);
  add(color, width, 0.2);
  group.dispose = () =>
    group.children.forEach(m => {
      m.geometry.dispose();
      m.material.dispose();
    });
  return group;
}
export const highlights = { selected: { color: 0xea580c, width: 4 }, hover: { color: 0xfb923c, width: 3 } };

// for a build without its edges, from an older c2c: the creases of its triangles
export function creases(geometry) {
  const points = new THREE.EdgesGeometry(geometry, 32).getAttribute('position').array,
    sharp = [];
  for (let i = 0; i < points.length; i += 6) sharp.push(points.slice(i, i + 6));
  return { sharp };
}
