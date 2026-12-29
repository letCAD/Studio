// The view cube: a small one that turns with the camera. Click a face, edge or corner to look from there
import * as THREE from 'three';
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { camera, controls, fitDistance, turnTo } from './scene.js';

const cubeCanvas = document.querySelector('#cube canvas');
const cubeRenderer = new THREE.WebGLRenderer({ canvas: cubeCanvas, antialias: true, alpha: true });
cubeRenderer.setPixelRatio(Math.min(devicePixelRatio, 2));
cubeRenderer.setSize(116, 116, false);
const cubeScene = new THREE.Scene();
const cubeCamera = new THREE.OrthographicCamera(-1.45, 1.45, 1.45, -1.45, 0.1, 10);
const cubeGeometry = new THREE.BoxGeometry(1.6, 1.6, 1.6).rotateX(Math.PI / 2); // keeps side labels upright with z up
export const cubeFaces = [
  [1, 0, 0],
  [-1, 0, 0],
  [0, 0, 1],
  [0, 0, -1],
  [0, -1, 0],
  [0, 1, 0],
].map(v => new THREE.Vector3(...v));

const cubeMaterials = cubeFaces.map(() => new THREE.MeshBasicMaterial({ transparent: true }));
const cube = new THREE.Mesh(cubeGeometry, cubeMaterials);
const cubeEdges = new THREE.LineSegments(
  new THREE.EdgesGeometry(cubeGeometry),
  new THREE.LineBasicMaterial({ transparent: true }),
);
cubeScene.add(cube, cubeEdges);
let cubeHover = -1;

export function paintCube() {
  const style = getComputedStyle(document.body);
  const dark = matchMedia('(prefers-color-scheme: dark)').matches;
  cubeMaterials.forEach((material, i) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 128, height: 128 });
    const g = canvas.getContext('2d');
    g.fillStyle =
      i === cubeHover ? (dark ? '#4a4020' : '#fef3c7') : dark ? 'rgba(39,39,42,.92)' : 'rgba(255,255,255,.92)';
    g.fillRect(0, 0, 128, 128);
    g.fillStyle = i === cubeHover ? style.getPropertyValue('--accent') : dark ? '#e4e4e7' : '#3f3f46';
    const words = page.cubeLabels[i].split(' ');
    const size = Math.min(26, 230 / Math.max(...words.map(w => w.length)));
    g.font = `600 ${size}px Inter, ui-sans-serif, system-ui, sans-serif`;
    g.textAlign = 'center';
    g.textBaseline = 'middle';
    words.forEach((w, n) => g.fillText(w, 64, 64 + (n - (words.length - 1) / 2) * size * 1.1));
    material.map?.dispose();
    material.map = new THREE.CanvasTexture(canvas);
    material.map.colorSpace = THREE.SRGBColorSpace;
    material.map.anisotropy = 4;
    material.needsUpdate = true;
  });
  cubeEdges.material.color.set(dark ? '#71717a' : '#a1a1aa');
  drawCube();
}

function drawCube() {
  const d = camera.position.clone().sub(controls.target).normalize();
  cubeCamera.position.copy(d).multiplyScalar(4);
  cubeCamera.up.copy(camera.up);
  cubeCamera.lookAt(0, 0, 0);
  cubeRenderer.render(cubeScene, cubeCamera);
}

// which face, and the direction to look from: near an edge or corner it takes in the neighbouring faces too
function cubeHit(e) {
  const r = cubeCanvas.getBoundingClientRect();
  const ray = new THREE.Raycaster();
  ray.setFromCamera(
    new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, (-(e.clientY - r.top) / r.height) * 2 + 1),
    cubeCamera,
  );
  const hit = ray.intersectObject(cube)[0];
  if (!hit) return;
  const p = hit.point,
    direction = new THREE.Vector3();
  for (const axis of ['x', 'y', 'z']) if (Math.abs(p[axis]) > 0.5) direction[axis] = Math.sign(p[axis]);
  return { face: hit.face.materialIndex, direction };
}
cubeCanvas.onpointermove = e => {
  const face = cubeHit(e)?.face ?? -1;
  if (face !== cubeHover) {
    cubeHover = face;
    paintCube();
  }
};
cubeCanvas.onpointerleave = () => {
  cubeHover = -1;
  paintCube();
};
cubeCanvas.onclick = e => {
  const hit = cubeHit(e);
  if (hit) turnTo(hit.direction);
};
$('home').onclick = () => turnTo(page.homeView.clone(), fitDistance(page.homeView));

controls.addEventListener('change', drawCube);
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', paintCube);
paintCube();
