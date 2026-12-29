// The keys of the whole page. The tools listen first, see tools.js, so Escape stops a tool before it closes anything here
import { page } from '../page.js';
import { $, forModel, inField } from '../helpers.js';
import { showExport } from '../building/export.js';
import { backToNow, steppedBack } from '../code/step-back.js';
import { stepHistory } from '../editing/history.js';
import { deletePart } from '../editing/parts.js';
import { chooseFolder, showOpenMenu } from '../model/open-model.js';
import { edgeTools, holeTool, mover, pushPull, ruler, tester } from '../tools.js';
import { isolate, select } from './selection.js';

addEventListener('keydown', e => {
  if (e.key !== 'Escape') return;
  if (tester.cancel()) return;
  if (!$('open-menu').hidden) {
    showOpenMenu(false);
    $('open').focus();
  } else if (!$('export-menu').hidden) {
    showExport(false);
    $('export').focus();
  } else if (!$('menu').hidden || !$('file-menu').hidden || !$('add-menu').hidden)
    $('menu').hidden = $('file-menu').hidden = $('add-menu').hidden = true;
  else if (e.target.matches('#source input, #code-slider input, #source textarea')) return;
  else if (steppedBack()) backToNow();
  else if (page.selected) select();
  else if (page.isolated) isolate();
});

// a button clicked with the mouse doesn't keep the focus while a shape tool is on, or Enter would press it again instead of applying
addEventListener('click', e => {
  if (e.detail && (edgeTools.on() || holeTool.on() || pushPull.on())) e.target.closest('main button')?.blur();
});

// the same as a click on their buttons
const shapeKeys = {
  c: '[data-bevel=chamfer]',
  f: '[data-bevel=fillet]',
  h: '[data-bevel=hollow]',
  m: '[data-move]',
  i: '[data-measure]',
  p: '[data-push]',
  s: '[data-draw]',
};
addEventListener('keydown', e => {
  const tool = shapeKeys[e.key.toLowerCase()];
  if (!tool || !forModel(e)) return;
  e.preventDefault();
  document.querySelector(tool).click();
});

addEventListener('keydown', e => {
  if (
    !['Delete', 'Backspace'].includes(e.key) ||
    e.metaKey ||
    e.ctrlKey ||
    e.altKey ||
    e.repeat ||
    !page.selected ||
    page.editing
  )
    return;
  if (inField(e) || edgeTools.on() || holeTool.on() || pushPull.on() || mover.on() || ruler.on() || tester.picking())
    return;
  e.preventDefault();
  deletePart(page.selected);
});

addEventListener('keydown', e => {
  if (!(e.metaKey || e.ctrlKey) || e.altKey || e.key.toLowerCase() !== 'z') return;
  if (e.target.matches('input:not([type=range], [type=checkbox], [type=color]), textarea')) return; // undoes the typing instead
  e.preventDefault();
  page.queue = page.queue.then(() => stepHistory(!e.shiftKey));
});

addEventListener('keydown', e => {
  if (!(isMac ? e.metaKey && !e.ctrlKey : e.ctrlKey) || e.altKey || e.shiftKey || e.key.toLowerCase() !== 'o') return;
  e.preventDefault();
  if (!e.repeat) chooseFolder();
});
