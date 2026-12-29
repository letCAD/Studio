// What a size changes: the surfaces it moves, in pink on the model. The server builds the model with the size a little larger
import * as THREE from 'three';
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { steppedAt } from '../code/step-back.js';
import { loader } from '../building/show-model.js';
import { plane } from '../view/scene.js';
import { drawSelection } from '../view/selection.js';

export const foundChanges = new Map(); // by size and model
export const changeMaterials = [
  { polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 },
  { transparent: true, opacity: 0.3, depthTest: false, depthWrite: false }, // also through the parts in front
].map(
  m =>
    new THREE.MeshStandardMaterial({
      color: 0xe5177b,
      emissive: 0x7a0c42,
      roughness: 0.65,
      side: THREE.DoubleSide,
      ...m,
    }),
);

export function pointAt(key) {
  page.pointedSize = key;
  findChanges();
}

// called again after every poll, so it follows the model
export async function findChanges() {
  const { report, building, code: version } = page.shown;
  const id = page.pointedSize && report && JSON.stringify([page.pointedSize, version, report.values.map(v => v.value)]);
  if (id === page.changesFor && (!id || foundChanges.has(id) || page.findingChanges)) return;
  page.changesFor = id;
  drawChanges();
  if (!id || foundChanges.has(id) || (!page.shown.changes && (building === 'code' || building === 'draft'))) return;
  const mine = (page.findingChanges = {});
  const result = await compareModels(page.pointedSize).catch(() => undefined);
  if (result) foundChanges.set(id, result);
  if (foundChanges.size > 400) foundChanges.delete(foundChanges.keys().next().value);
  if (page.findingChanges !== mine) return;
  page.findingChanges = undefined;
  if (page.changesFor === id) drawChanges(); // without a result the next poll tries again
}

async function compareModels(key) {
  await new Promise(r => setTimeout(r, 150)); // not for sizes that are only passed
  if (page.pointedSize === key) return tryLarger(key);
}
// next: the sizes that come after it, which the server finds meanwhile
export async function tryLarger(key, next = []) {
  const reply = await post('/nudge', [key, ...next]);
  if (reply.status === 404) return { error: 'Restart the viewer to see what it changes' };
  if (reply.status === 422) return { error: "Couldn't find what it changes" };
  if (!reply.ok) return;
  // the server compares the two drafts (StudioCore's SurfaceChanges) and sends the changed surfaces as STL
  const { parts } = await reply.json();
  const shapes = await Promise.all(parts.map(p => loader.loadAsync(p.file)));
  return {
    parts: parts.map((p, i) => ({
      name: p.name,
      moves: p.moves,
      rates: p.rates,
      positions: shapes[i].getAttribute('position').array,
    })),
  };
}

export function drawChanges() {
  const parts = foundChanges.get(page.changesFor)?.parts ?? [];
  for (const p of page.pieces) {
    for (const m of p.marks) {
      p.root.remove(m);
      m.geometry.dispose();
    }
    const part = !steppedAt(p.name) && parts.find(c => c.name === p.name);
    if (!part) {
      p.marks = [];
      continue;
    }
    const geometry = new THREE.BufferGeometry().setAttribute('position', new THREE.BufferAttribute(part.positions, 3));
    geometry.computeVertexNormals();
    p.marks = changeMaterials.map(m => Object.assign(new THREE.Mesh(geometry, m), { renderOrder: 101 }));
    p.root.add(...p.marks);
  }
  page.pointing = parts.length > 0;
  for (const m of changeMaterials) m.clippingPlanes = $('axis').value ? [plane] : null;
  drawSelection();
}

export const shownModel = () =>
  page.shown.report &&
  (!page.shown.building || page.shown.changes) && [page.shown.code, page.shown.report.values.map(v => v.value)];
