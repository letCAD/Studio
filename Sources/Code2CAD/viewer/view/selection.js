// The selected part, and one layer or part shown alone
import * as THREE from 'three';
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { showCode } from '../code/code-pane.js';
import { offerInside } from '../code/library-code.js';
import { filterSizes } from '../model/sizes.js';
import { pointAt } from '../instant-preview/changes.js';
import { placePreview, previewView } from '../instant-preview/show-preview.js';
import { codeSteps, mover, sizeLabels, suggested } from '../tools.js';
import { lineColor, strengths } from './edges.js';
import { arrange } from './pieces.js';
import { camera, controls, lookFrom, redraw } from './scene.js';

export const isShown = p =>
  suggested.showing()
    ? false
    : page.isolated
      ? page.isolated.part
        ? p.name === page.isolated.part
        : p.group.label === page.isolated.layer
      : p.group.on;
export function isolate(next) {
  page.isolated = next && JSON.stringify(next) !== JSON.stringify(page.isolated) ? next : undefined;
  if (page.isolated) mover.stop(); // a part is moved among the others
  // focus: while isolated, changes build only what is shown; the server builds the rest again if a change replaced it
  post('/focus', { parts: page.isolated ? page.pieces.filter(isShown).map(p => p.name) : null });
  page.allSizes = false;
  drawIsolation();
  filterSizes();
  const layer =
    page.isolated &&
    (page.groups.find(g => g.label === page.isolated.layer) ??
      page.pieces.find(p => p.name === page.isolated.part)?.group);
  if (layer?.file) showCode(layer.file, layer.find); // its code, at its function
  arrange();
  lookFrom(camera.position.clone().sub(controls.target));
}
export function drawIsolation() {
  const name = page.isolated?.part?.replaceAll('_', ' ') ?? page.isolated?.layer;
  $('isolated').hidden = !page.isolated;
  $('isolated').firstChild.textContent = page.isolated ? `Only ${name}` : '';
  for (const g of page.groups) {
    g.row?.classList.toggle(
      'aside',
      !!page.isolated &&
        !(page.isolated.layer === g.label || page.pieces.some(p => p.name === page.isolated.part && p.group === g)),
    );
    if (!g.alone) continue;
    const on = page.isolated?.layer === g.label;
    g.alone.setAttribute('aria-pressed', on);
    g.alone.title = on ? 'Show all again' : `Isolate: show only ${g.label}`;
  }
}
$('isolated').lastChild.onclick = () => isolate();

const grey = new THREE.Color(0xb4bac4);
export function drawSelection() {
  if (previewView.tree) placePreview(); // a layer's transparency changed
  const chosen = page.pieces.find(p => p.name === page.selected && isShown(p)),
    piece = page.pointing ? undefined : chosen; // what a size changes is shown on all of them
  for (const p of page.pieces) {
    const color = new THREE.Color(p.tint);
    if (piece ? p !== piece : page.pointing) color.lerp(grey, 0.8);
    p.solid.material.color.copy(color);
    p.solid.material.emissive.copy(color).multiplyScalar(p === piece ? 0.25 : 0);
    p.face.material.color.copy(color).multiplyScalar(0.75);
    p.edges.material.uniforms.uSharp.value.copy(lineColor(color, strengths.sharp));
    p.edges.material.uniforms.uSmooth.value.copy(lineColor(color, strengths.smooth));
    p.edges.material.uniforms.uOpacity.value = (piece && p !== piece) || page.pointing ? 0.45 : 1;
    p.edges.userData.bold = p === piece ? 1.6 : 1;
    fade(p);
  }
  for (const g of page.groups) {
    g.row?.classList.toggle('selected', g === chosen?.group);
    if (!g.row) continue;
    g.row.hidden = page.pieces.length > 0 && !page.pieces.some(p => p.group === g);
    // its slider stays in sight, unless the one for all parts says the same
    g.row.classList.toggle('clear', g.printed ? g.slider.value !== $('opacity').value : g.clear > 0);
  }
  sizeLabels.selected();
  redraw();
}

function fade(p) {
  const clear = p.group.clear;
  for (const m of [p.solid.material, p.face.material, ...p.counters.map(c => c.material)]) {
    if (m.transparent !== clear > 0) {
      m.transparent = clear > 0;
      m.needsUpdate = true;
    }
  }
  for (const m of [p.solid.material, p.face.material]) {
    m.opacity = 1 - clear;
    m.depthWrite = !clear;
  }
  p.edges.material.uniforms.uOpacity.value *= 1 - 0.6 * clear; // an outline stays at full transparency
}

export function select(name) {
  page.selected = name;
  pointAt();
  drawSelection();
  offerInside(name);
  codeSteps.part(page.pieces.find(p => p.name === name)?.group.label);
}
