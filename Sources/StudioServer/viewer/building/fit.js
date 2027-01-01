// How parts fit: overlaps in red, parts nearer than the gap asked for in orange, both listed in the panel
import * as THREE from 'three';
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { steppedBack } from '../code/step-back.js';
import { tester } from '../tools.js';
import { showsChecks } from './checks.js';
import { markChecks } from '../view/panels.js';
import { controls, plane, redraw, scene } from '../view/scene.js';

export const fitRoot = new THREE.Group(); // how near parts come, drawn by drawFit
scene.add(fitRoot);

const fitColors = { overlap: 0xe11d1d, close: 0xf97316, expected: 0x9ca3af };
const fitStore = () => `code2cad.gap:${page.fit?.title ?? ''}`;
const pairName = f =>
  [f.a, f.b]
    .filter(Boolean)
    .map(n => n.replaceAll('_', ' '))
    .join(' / ');

// the gap set on this page, or nothing for the build's
function keptGap() {
  const kept = localStorage.getItem(fitStore());
  return kept === null || isNaN(+kept) ? undefined : +kept;
}

export async function loadFits() {
  const gap = keptGap();
  const reply = await fetch('/fits' + (gap === undefined ? '' : `?gap=${gap}`)).catch(() => undefined);
  page.fitList = reply?.ok ? await reply.json() : null;
  drawFit();
}

export function drawFit() {
  for (const o of [...fitRoot.children]) {
    fitRoot.remove(o);
    if (!o.userData.shared) o.geometry?.dispose();
    o.material?.dispose();
  }
  $('fit').hidden = !page.fit;
  markChecks();
  if (!page.fit || !page.fitList || !showsChecks()) return redraw();
  if (document.activeElement !== $('gap')) $('gap').value = +page.fitList.gap.toFixed(3);
  $('gap').max = page.fit.reach;
  const list = page.fitList.items.filter(i => page.fit.fits[i.index]).map(i => ({ ...i, f: page.fit.fits[i.index] }));
  $('fit').querySelector('span').textContent = page.fitList.text;
  drawCheck();
  const r = Math.max(page.bounds.getSize(new THREE.Vector3()).length() * 0.004, 0.12);
  const axis = $('axis').value;
  const add = o => {
    if (o.material) o.material.clippingPlanes = axis ? [plane] : null;
    o.renderOrder = 102;
    fitRoot.add(o);
  };
  for (const { f, kind, key } of list) {
    const color = fitColors[kind],
      big = key === page.pickedFit ? 1.8 : 1;
    if (f.file && page.fitShapes.has(f.file)) {
      const geometry = page.fitShapes.get(f.file);
      // solid where it can be seen, and faintly through the parts in front
      add(
        Object.assign(
          new THREE.Mesh(
            geometry,
            new THREE.MeshStandardMaterial({
              color,
              emissive: color,
              emissiveIntensity: 0.35,
              roughness: 0.6,
              side: THREE.DoubleSide,
              polygonOffset: true,
              polygonOffsetFactor: -3,
              polygonOffsetUnits: -3,
            }),
          ),
          { userData: { shared: true } },
        ),
      );
      add(
        Object.assign(
          new THREE.Mesh(
            geometry,
            new THREE.MeshBasicMaterial({
              color,
              transparent: true,
              opacity: key === page.pickedFit ? 0.6 : 0.35,
              depthTest: false,
              depthWrite: false,
            }),
          ),
          { userData: { shared: true } },
        ),
      );
      continue;
    }
    if (!f.points) continue;
    const [p, q] = f.points.map(a => new THREE.Vector3(...a));
    for (const at of f.distance > 0 ? [p, q] : [p]) {
      const dot = new THREE.Mesh(
        new THREE.SphereGeometry(r * big, 16, 12),
        new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true, opacity: 0.9 }),
      );
      dot.position.copy(at);
      add(dot);
    }
    if (f.distance > 0)
      add(
        new THREE.Line(
          new THREE.BufferGeometry().setFromPoints([p, q]),
          new THREE.LineBasicMaterial({ color, depthTest: false, transparent: true }),
        ),
      );
  }
  fitRoot.visible =
    Number($('explode').value) === 0 &&
    !steppedBack() &&
    !tester.showing() &&
    !page.pieces.some(p => p.moved.lengthSq());
  $('fit')
    .querySelector('ul')
    .replaceChildren(
      ...list.map(({ f, kind, key, amount, title }) => {
        const li = document.createElement('li');
        li.className = kind + (key === page.pickedFit ? ' picked' : '');
        li.title = title;
        li.append(key, Object.assign(document.createElement('small'), { textContent: amount }));
        li.onclick = () => {
          page.pickedFit = page.pickedFit === key ? undefined : key;
          if (page.pickedFit && f.points) {
            controls.target.copy(
              new THREE.Vector3(...f.points[0]).add(new THREE.Vector3(...f.points[1])).multiplyScalar(0.5),
            );
            controls.update();
          }
          drawFit();
        };
        return li;
      }),
    );
  redraw();
}
// builds look for clashes on the meshes, in a moment; Check measures the exact shapes, which can take minutes
export function drawCheck() {
  const checking = page.shown.building === 'check';
  $('check').hidden = !page.fit?.quick && !checking;
  $('check').disabled = checking;
  $('check').textContent = checking ? 'Checking…' : 'Check';
  $('check').title =
    'The list is from a quick check, right to a few hundredths of a mm. Check measures the exact shapes and the requirements, and draws where parts overlap, which can take minutes. Exporting everything and letcad build always do';
}
$('check').onclick = async () => {
  $('check').disabled = true;
  const reply = await post('/check', {}).catch(() => undefined);
  if (reply?.ok) return;
  page.notice = reply ? "Couldn't check, restart the viewer first" : "Couldn't check, the builder isn't running";
  drawCheck();
};
$('gap').oninput = () => {
  const value = Number($('gap').value);
  if ($('gap').value === '' || !(value >= 0)) return;
  localStorage.setItem(fitStore(), value);
  loadFits();
};
