// What of the model is under the pointer
import * as THREE from 'three';
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { tester } from '../tools.js';
import { camera, plane, renderer } from './scene.js';
import { isShown } from './selection.js';

export function hitAt(e) {
  const r = renderer.domElement.getBoundingClientRect();
  const ray = new THREE.Raycaster();
  ray.setFromCamera(
    new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2),
    camera,
  );
  return hitOn(ray);
}
export function hitOn(ray) {
  const hits = ray
    .intersectObjects(
      page.pieces.filter(p => tester.shows(p.name) ?? isShown(p)).map(p => p.solid),
      false,
    )
    .filter(h => !$('axis').value || plane.distanceToPoint(h.point) >= 0)
    .map(hit => ({ hit, piece: page.pieces.find(p => p.solid === hit.object) }));
  return hits.find(h => h.piece.group.clear < 0.3) ?? hits[0]; // what shows through comes first
}
export const pieceAt = e => hitAt(e)?.piece;
