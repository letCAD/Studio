// The scene the model is in: its camera, lights and the plane that cuts it, and how the camera looks at it
import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { page } from '../page.js';
import { $ } from '../helpers.js';

export const renderer = new THREE.WebGLRenderer({ canvas: $('view'), antialias: true, alpha: true, stencil: true });
export const sharp = Math.min(devicePixelRatio, 2);
renderer.setPixelRatio(sharp);
renderer.localClippingEnabled = true;
export const scene = new THREE.Scene();
export const camera = new THREE.PerspectiveCamera(32, 1, 1, 3000);
camera.up.set(0, 0, 1);
export const controls = new OrbitControls(camera, renderer.domElement);
scene.add(new THREE.HemisphereLight(0xffffff, 0x8890a0, 2));
export const lamp = new THREE.DirectionalLight(0xffffff, 2.2);
camera.add(lamp);
lamp.position.set(60, 80, 100);
scene.add(camera);

export const plane = new THREE.Plane(new THREE.Vector3(-1, 0, 0), 0);

export const redraw = () => {
  page.dirty = true;
};
controls.addEventListener('change', redraw);

new ResizeObserver(() => {
  const { clientWidth: w, clientHeight: h } = renderer.domElement.parentElement;
  renderer.setSize(w, h, false);
  const whole = inView();
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
  if (whole) keepInView();
  redraw();
}).observe(renderer.domElement.parentElement);

const corners = (box = page.bounds) =>
  [0, 1, 2, 3, 4, 5, 6, 7].map(
    i => new THREE.Vector3(...['x', 'y', 'z'].map((axis, n) => box[(i >> n) & 1 ? 'max' : 'min'][axis])),
  );

// What the camera draws goes from in front of the model to well behind it, however large it is or far it's zoomed out. The
// start moves along, as from 1 mm to many metres there aren't enough steps of depth to tell close faces apart
export function reach() {
  const size = page.bounds.getSize(new THREE.Vector3()).length(),
    gap = page.bounds.distanceToPoint(camera.position);
  camera.near = Math.max((gap - size) / 2, 1);
  camera.far = Math.max((gap + size) * 3, 3000);
  camera.updateProjectionMatrix();
}

// how far away the whole model is in view from there, clear of the icons on the right
export function fitDistance(direction, box = page.bounds) {
  const { clientWidth: w, clientHeight: h } = renderer.domElement.parentElement;
  const center = box.getCenter(new THREE.Vector3()),
    d = direction.clone().normalize();
  const right = new THREE.Vector3().crossVectors(camera.up, d);
  if (right.lengthSq() < 1e-6) right.set(1, 0, 0);
  const up = new THREE.Vector3().crossVectors(d, right.normalize());
  const tall = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2)),
    free = (length, margin) => Math.max(1 - (2 * margin) / Math.max(length, 1), 0.5);
  const wide = tall * camera.aspect * free(w, $('right').offsetWidth + 24),
    high = tall * free(h, 24);
  return Math.max(
    box.getSize(new THREE.Vector3()).length() * 2,
    ...corners(box).map(p => {
      p.sub(center);
      return p.dot(d) + Math.max(Math.abs(p.dot(right)) / wide, Math.abs(p.dot(up)) / high);
    }),
  );
}

export function lookFrom(direction) {
  controls.target.copy(page.bounds.getCenter(new THREE.Vector3()));
  camera.position.copy(controls.target).addScaledVector(direction.clone().normalize(), fitDistance(direction));
  controls.update();
  redraw();
}

// a model that was whole in view stays so when it gets larger or its view smaller; one that was zoomed in on is left alone
export function inView() {
  camera.updateMatrixWorld();
  return corners().every(p => {
    p.project(camera);
    return Math.max(Math.abs(p.x), Math.abs(p.y)) <= 1;
  });
}
export function keepInView() {
  if (!inView()) lookFrom(camera.position.clone().sub(controls.target));
}

// turn the camera round the model, or another place, to look from a direction, keeping the zoom unless a distance is given
let turning;
export function turnTo(direction, away, center = page.bounds.getCenter(new THREE.Vector3())) {
  const to = direction.clone().normalize();
  if (Math.abs(to.z) > 0.999) to.set(0, -0.001 * Math.sign(to.z || 1), to.z).normalize(); // straight up or down has no "up"
  const from = camera.position.clone().sub(controls.target);
  const distance = from.length(),
    far = away ?? distance,
    start = performance.now();
  const spin = new THREE.Quaternion().setFromUnitVectors(from.clone().normalize(), to);
  const target0 = controls.target.clone();
  cancelAnimationFrame(turning);
  const step = now => {
    const t = Math.min((now - start) / 350, 1),
      ease = 1 - (1 - t) ** 3;
    controls.target.lerpVectors(target0, center, ease);
    const d = from.clone().normalize().applyQuaternion(new THREE.Quaternion().slerp(spin, ease));
    camera.position.copy(controls.target).addScaledVector(d, THREE.MathUtils.lerp(distance, far, ease));
    controls.update();
    redraw();
    if (t < 1) turning = requestAnimationFrame(step);
  };
  turning = requestAnimationFrame(step);
}
