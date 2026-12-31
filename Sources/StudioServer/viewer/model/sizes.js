// The sizes: a slider, a switch or choices for each, and what happens when one changes
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { rebuild } from '../building/follow.js';
import { drawCode, showSizeCode } from '../code/code-pane.js';
import { placeOf, saveNumbers, unsaved } from '../code/numbers.js';
import { keepHistory } from '../editing/history.js';
import { choicePicker } from './choices.js';
import { drawTemplates } from './templates.js';
import { pointAt } from '../instant-preview/changes.js';
import { preview } from '../instant-preview/show-preview.js';
import { asker, sizeLabels, suggested } from '../tools.js';

export const inputs = new Map();
export const sizeID = v => `size:${v.key}`; // not its bare name: a size called axis or fit would be taken for the page's own #axis or #fit

export const openAdvanced = new Set(); // the groups whose advanced sizes are unfolded

// called again when the code adds a size or changes a default
export function makeSizes(values) {
  const sections = new Map();
  const advanced = new Map(); // group: the fold its `code2cad: advanced` sizes go in, closed until opened
  const open = [...document.querySelectorAll('#sizes > details[open] > summary')].map(s => s.textContent);
  inputs.clear();
  $('sizes').replaceChildren();
  for (const v of values) {
    if (!sections.has(v.group)) {
      const section = document.createElement('details');
      section.open = open.length ? open.includes(v.group) : sections.size < 2;
      section.append(Object.assign(document.createElement('summary'), { textContent: v.group }));
      sections.set(v.group, section);
      $('sizes').append(section);
    }
    const row = Object.assign(document.createElement('div'), { className: 'size' });
    const label = Object.assign(document.createElement('label'), { textContent: v.label, htmlFor: sizeID(v) });
    const limits = { min: v.min, max: v.max, value: v.value };
    const number = Object.assign(document.createElement('input'), {
      type: 'number',
      id: sizeID(v),
      step: v.whole ? 1 : 'any',
      ...limits,
    });
    const slider = Object.assign(document.createElement('input'), {
      type: 'range',
      step: v.whole ? 1 : v.max - v.min > 20 ? 0.1 : 0.05,
      ...limits,
    }); // an Int moves in whole steps
    slider.setAttribute('aria-label', v.label);
    slider.value = v.value;
    slider.addEventListener('input', () => {
      page.edited = true;
      number.value = slider.value;
      drawSizes();
      preview();
    });
    slider.addEventListener('change', sizesChanged);
    number.addEventListener('change', () => {
      const typed = Number.parseFloat(number.value),
        n = v.whole ? Math.round(typed) : typed;
      number.value = Number.isFinite(n) ? Math.min(v.max, Math.max(v.min, n)) : v.standard;
      slider.value = number.value;
      sizesChanged();
    });
    const restore = Object.assign(document.createElement('button'), { className: 'restore', textContent: '×' });
    restore.onclick = () => {
      number.value = slider.value = committedSize(v.key);
      (box ?? slider).focus(); // the button is hidden now
      sizesChanged();
    };
    const tick = Object.assign(document.createElement('span'), { className: 'tick' });
    tick.style.setProperty('--at', Math.min(1, Math.max(0, (v.standard - v.min) / (v.max - v.min))));
    // hovering the eye marks in pink what the size changes on the model, only while it is pointed at
    const eye = Object.assign(document.createElement('button'), {
      type: 'button',
      className: 'eye',
      title: 'Show what this changes',
      ariaLabel: `Show what ${v.label} changes`,
    });
    const look = on => {
      eye.classList.toggle('on', on);
      pointAt(on ? v.key : page.pointedSize === v.key ? undefined : page.pointedSize);
    };
    eye.addEventListener('pointerenter', () => look(true));
    eye.addEventListener('pointerleave', () => {
      if (document.activeElement !== eye) look(false);
    });
    eye.addEventListener('focus', () => look(true));
    eye.addEventListener('blur', () => look(false));
    const name = Object.assign(document.createElement('span'), { className: 'name' });
    name.append(label, eye);
    row.append(name, restore, number, slider, tick);
    let box, pick;
    if (v.toggle) {
      box = Object.assign(document.createElement('input'), { type: 'checkbox', id: sizeID(v) });
      box.onchange = () => {
        number.value = slider.value = Number(box.checked);
        sizesChanged();
      };
      row.classList.add('switch');
      row.replaceChildren(box, label, restore); // a switch has no eye: on or off isn't a size to nudge
    } else if (v.choices) {
      pick = choicePicker(v, value => {
        page.edited = true;
        number.value = slider.value = value;
        drawSizes();
        sizesChanged();
      });
      row.classList.add('choices');
      row.replaceChildren(name, restore, pick.element);
      label.htmlFor = pick.element.tagName === 'SELECT' ? sizeID(v) : '';
      restore.onclick = () => {
        number.value = slider.value = committedSize(v.key);
        pick.element.focus();
        sizesChanged();
      };
    }
    for (const event of ['focusin', 'pointerdown'])
      row.addEventListener(event, e => {
        if (!e.target.closest('.eye')) showSizeCode(v.key);
      });
    if (v.advanced && !advanced.has(v.group)) {
      const fold = Object.assign(document.createElement('details'), {
        className: 'advanced',
        open: openAdvanced.has(v.group),
      });
      fold.append(
        Object.assign(document.createElement('summary'), {
          textContent: 'Advanced',
          title: 'Tuning sizes, marked `advanced` in the code',
        }),
      );
      fold.addEventListener('toggle', () => {
        if (fold.open) openAdvanced.add(v.group);
        else openAdvanced.delete(v.group);
      });
      advanced.set(v.group, fold);
    }
    (v.advanced ? advanced.get(v.group) : sections.get(v.group)).append(row);
    inputs.set(v.key, {
      row,
      number,
      slider,
      box,
      pick,
      restore,
      tick,
      label: v.label,
      min: v.min,
      max: v.max,
      choices: v.choices,
      names: v.names,
      whole: v.whole,
      standard: v.standard,
    });
  }
  for (const [group, fold] of advanced) sections.get(group).append(fold); // after the group's other sizes
  drawSizes();
  filterSizes();
}

export function filterSizes() {
  const layer =
    page.isolated &&
    (page.groups.find(g => g.label === page.isolated.layer) ??
      page.pieces.find(p => p.name === page.isolated.part)?.group);
  const reads = layer && !page.allSizes ? page.workedOut.reads[layer.label] : null; // found by the server, StudioCore's RelatedSizes
  let count = 0;
  for (const [key, i] of inputs) {
    const hide = !!reads && !reads.includes(key);
    i.row.classList.toggle('unrelated', hide);
    if (!hide) count++;
  }
  for (const section of $('sizes').querySelectorAll('details'))
    section.classList.toggle('unrelated', !section.querySelector('.size:not(.unrelated)'));
  tintSizes();
  const filtering = !!(layer && page.workedOut.reads[layer.label]);
  $('size-filter').hidden = !filtering;
  if (!filtering) return;
  $('size-filter').firstChild.textContent = page.allSizes
    ? `All sizes, ${layer.label} isolated`
    : `Sizes ${layer.label} uses: ${count} of ${inputs.size}`;
  $('size-filter').lastChild.textContent = page.allSizes ? `Only ${layer.label}'s` : 'Show all sizes';
}
$('size-filter').lastChild.onclick = () => {
  page.allSizes = !page.allSizes;
  filterSizes();
};

// a slider takes the colour of the layer whose struct declares its size, changed or not: `var diameter` in `struct Battery`
// is the Battery layer's. Sizes of a struct that is no layer's, like the model or what parts share, keep the usual one
export const layerOf = key => page.groups.find(g => g.shown && g.label === page.workedOut.colors.sizes[key]);
export function tintSizes() {
  for (const [key, i] of inputs) {
    const layer = layerOf(key);
    if (layer)
      i.slider.style.setProperty('--fill', layer.shown); // on the slider itself, so its copy in the code has it too
    else i.slider.style.removeProperty('--fill');
    i.slider.title = layer ? `A size of ${layer.label}` : '';
  }
  sizeLabels.values(); // their names on the model too
}

// only the sizes that differ from the Swift defaults
export function currentSizes() {
  return Object.fromEntries(
    [...inputs].filter(([, i]) => Number(i.number.value) !== i.standard).map(([k, i]) => [k, Number(i.number.value)]),
  );
}

// the code is what counts: a size is changed when its value isn't the one in the last commit
function committedSize(key) {
  return placeOf(key)?.committed ?? inputs.get(key)?.standard;
}
export function committedSizes() {
  return Object.fromEntries([...inputs.keys()].map(k => [k, committedSize(k)]));
}

export function drawSizes() {
  const now = currentSizes();
  sizeLabels.values();
  drawTemplates();
  for (const [key, i] of inputs) {
    const base = committedSize(key);
    i.row.classList.toggle('changed', Number(i.number.value) !== base);
    const was = i.box ? (base ? 'on' : 'off') : (i.names?.[base] ?? base);
    i.restore.title = `Back to ${was}, as in the last commit`;
    i.restore.ariaLabel = `${i.label}, back to ${was}`;
    i.tick.style.setProperty('--at', Math.min(1, Math.max(0, (base - i.min) / (i.max - i.min))));
    if (i.box) i.box.checked = Number(i.number.value) > 0.5;
    i.pick?.draw(Number(i.number.value));
  }
  for (const section of $('sizes').querySelectorAll('details'))
    section.firstChild.dataset.changed = section.querySelectorAll('.changed').length || '';
  $('save').hidden = $('save').disabled = unsaved().length === 0; // sizes write themselves, this is left for a write that failed
  $('reset').disabled = !$('sizes').querySelector('.size.changed');
  if (JSON.stringify(now) !== page.drawnTrials) drawCode();
}

export function setSizes(values) {
  for (const [key, i] of inputs) i.number.value = i.slider.value = values[key] ?? i.standard;
  drawSizes();
}

// several at once, as a template does: one build, and one step back
export function changeSizes(values) {
  for (const [key, value] of Object.entries(values)) {
    const i = inputs.get(key);
    if (i) i.number.value = i.slider.value = value;
  }
  sizesChanged();
}

export function sizesChanged() {
  asker.busy();
  suggested.hide();
  page.edited = true;
  drawSizes();
  preview();
  if ($('live').checked) rebuild();
  writeLater();
}

// a size let go of goes into its Swift file, so git sees it; a short wait keeps arrow-key steps to one write and one ⌘Z
export let writeTimer;
function writeLater() {
  clearTimeout(writeTimer);
  writeTimer = setTimeout(() => {
    if (page.editing || page.holding) return writeLater(); // the code's own number saves itself, a drag writes when it ends
    page.queue = page.queue.then(async () => {
      const edits = unsaved();
      if (!edits.length) return;
      page.notice = '';
      if (await saveNumbers(edits)) keepHistory([...page.history.undo, edits], []);
      drawCode();
      drawSizes();
    });
  }, 400);
}

$('sizes').addEventListener('pointerdown', () => {
  page.holding = true;
});
for (const end of ['pointerup', 'pointercancel'])
  addEventListener(
    end,
    () => {
      page.holding = false;
    },
    true,
  );
