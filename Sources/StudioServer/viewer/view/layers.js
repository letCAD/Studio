// The list of parts, a row for each layer: its colour, opacity and whether it is shown
import * as THREE from 'three';
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { showPart } from '../code/library-code.js';
import { pickColor } from '../model/colours.js';
import { codeSteps, renamer } from '../tools.js';
import { addButton, openMenu } from './part-menu.js';
import { arrange } from './pieces.js';
import { turnTo } from './scene.js';
import { drawIsolation, drawSelection, isolate, select } from './selection.js';
import { cubeFaces, paintCube } from './view-cube.js';

const eyeIcon =
  '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/><path class="slash" d="M4 20 20 4"/></svg>';
export const fadeRow = $('see-through'); // kept at the foot of the layer card, which is redrawn
const aloneIcon =
  '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="7"/><circle class="dot" cx="12" cy="12" r="1.5"/><path d="M12 2v5M12 17v5M2 12h5M17 12h5"/></svg>';

// the layer list, title and camera buttons, kept when only sizes change
export function makeLayers(report) {
  const now = JSON.stringify([report.title, report.layers, report.views]);
  if (now === page.drawnLayers) return;
  page.drawnLayers = now;
  document.title = $('title').textContent = report.title;
  const old = new Map(page.groups.map(g => [g.label, g]));
  page.groups = report.layers.map(l => ({
    ...l,
    on: old.get(l.label)?.on ?? l.visible,
    clear: old.get(l.label)?.clear ?? 0,
  }));
  page.shownFile ??= page.groups.find(g => g.file)?.file;
  const rows = Object.assign(document.createElement('div'), { id: 'rows' });
  for (const printed of [true, false]) {
    const list = page.groups.filter(g => g.printed === printed),
      section = document.createElement('section');
    rows.append(section);
    if (!printed && list.length) {
      const title = document.createElement('h2'),
        fold = Object.assign(document.createElement('button'), {
          type: 'button',
          title: 'Only shown, not made: bought or existing parts, .ghost() in the code',
          innerHTML: `<svg viewBox="0 0 10 10" aria-hidden="true"><path d="M3 1.5 7 5 3 8.5"/></svg>Reference<small>${list.length}</small>`,
        });
      const draw = () => {
        const open = page.unfolded ?? page.groups.length <= 8; // folded at first in a long list
        fold.setAttribute('aria-expanded', open);
        section.classList.toggle('folded', !open);
      };
      fold.onclick = () => {
        page.unfolded = fold.getAttribute('aria-expanded') !== 'true';
        draw();
      };
      draw();
      title.append(fold);
      section.append(title);
    }
    for (const g of list) {
      const row = Object.assign(document.createElement('div'), { className: 'layer' });
      const show = Object.assign(document.createElement('button'), { className: 'eye', innerHTML: eyeIcon });
      const draw = () => {
        show.setAttribute('aria-pressed', g.on);
        show.title = g.on ? 'Hide' : 'Show';
        row.classList.toggle('off', !g.on);
      };
      show.setAttribute('aria-label', `Show ${g.label}`);
      show.onclick = () => {
        g.on = !g.on;
        draw();
        arrange();
      };
      draw();
      const swatch = Object.assign(document.createElement('div'), { className: 'swatch' });
      swatch.style.background = `#${g.color.toString(16).padStart(6, '0')}`;
      g.picker = Object.assign(document.createElement('input'), {
        type: 'color',
        hidden: true,
        ariaLabel: `${g.label}, colour`,
      });
      g.picker.oninput = () => pickColor(g, g.picker.value, false);
      g.picker.onchange = g.picker.onblur = () => {
        if (page.choosing) pickColor(g, g.picker.value, true);
      };
      swatch.append(g.picker);
      g.swatch = swatch;
      g.slider = Object.assign(document.createElement('input'), {
        className: 'see',
        type: 'range',
        min: 0,
        max: 1,
        step: 0.01,
        value: 1 - g.clear,
        title: 'Opacity',
        ariaLabel: `${g.label}, opacity`,
      });
      g.slider.oninput = () => {
        g.clear = 1 - Number(g.slider.value);
        drawSelection();
      };
      g.alone = Object.assign(document.createElement('button'), {
        className: 'alone',
        innerHTML: aloneIcon,
        ariaLabel: `Isolate ${g.label}`,
      });
      g.alone.onclick = () => isolate({ layer: g.label });
      const name = Object.assign(document.createElement('span'), { textContent: g.label, title: g.label });
      name.ondblclick = () => {
        const mine = page.pieces.filter(p => p.group === g),
          at = name.getBoundingClientRect();
        if (mine.length === 1) renamer.open(mine[0].name, at);
        else renamer.tell('Several parts are in this row. To rename one, right-click it on the model', at);
      };
      // selected as on the model, for its code or the Delete key
      name.onclick = () => {
        const mine = page.pieces.filter(p => p.group === g);
        if (mine.length !== 1) return;
        select(mine[0].name);
        showPart(mine[0].name, g);
      };
      row.oncontextmenu = e => {
        const mine = page.pieces.filter(p => p.group === g);
        if (mine.length !== 1) return;
        e.preventDefault();
        openMenu(mine[0].name, e);
      };
      row.append(swatch, name, g.slider, g.alone, show);
      g.row = row;
      row.dataset.label = g.label;
      section.append(row);
    }
  }
  $('layers').replaceChildren(
    Object.assign(document.createElement('h2'), { textContent: 'Parts' }),
    rows,
    fadeRow,
    addButton,
  );
  codeSteps.draw();
  drawIsolation();
  // views along an axis name a cube face, the first is the home button, the rest stay buttons
  page.cubeLabels = ['Right', 'Left', 'Top', 'Bottom', 'Front', 'Back'];
  const loose = report.views.filter((v, n) => {
    const d = new THREE.Vector3(...v.direction).normalize();
    const face = cubeFaces.findIndex(f => f.dot(d) > 0.99);
    if (face >= 0) page.cubeLabels[face] = v.label;
    return face < 0 && n > 0;
  });
  if (report.views[0]) page.homeView = new THREE.Vector3(...report.views[0].direction);
  $('home').title = `Back to ${report.views[0]?.label ?? 'the first view'}`;
  paintCube();
  $('views').replaceChildren(
    ...loose.map(v =>
      Object.assign(document.createElement('button'), {
        textContent: v.label,
        onclick: () => turnTo(new THREE.Vector3(...v.direction)),
      }),
    ),
  );
}

$('opacity').oninput = () => {
  for (const g of page.groups.filter(g => g.printed)) {
    g.slider.value = $('opacity').value;
    g.clear = 1 - Number(g.slider.value);
  }
  drawSelection();
};
