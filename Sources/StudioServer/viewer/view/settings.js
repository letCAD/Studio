// The settings behind their icon, and the buttons beside it
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { rebuild } from '../building/follow.js';
import { drawCode } from '../code/code-pane.js';
import { saveNumbers, unsaved } from '../code/numbers.js';
import { keepHistory } from '../editing/history.js';
import { committedSizes, drawSizes, setSizes, sizesChanged } from '../model/sizes.js';
import { hidePreview, preview } from '../instant-preview/show-preview.js';
import { compared } from '../tools.js';
import { arrange } from './pieces.js';

// the switches are behind an icon, until it is clicked again, or anything else is
function openSettings(open) {
  $('settings').hidden = !open;
  $('open-settings').setAttribute('aria-expanded', open);
}
$('open-settings').onclick = () => openSettings($('settings').hidden);
addEventListener(
  'pointerdown',
  e => {
    if (!$('settings').contains(e.target) && !$('open-settings').contains(e.target)) openSettings(false);
  },
  true,
);
addEventListener(
  'keydown',
  e => {
    if (e.key !== 'Escape' || $('settings').hidden) return;
    e.stopImmediatePropagation();
    openSettings(false);
    $('open-settings').focus();
  },
  true,
);
const themes = $('theme').querySelectorAll('button');
const showTheme = () => {
  for (const b of themes) b.setAttribute('aria-checked', b.dataset.theme === theme.chosen);
};
for (const b of themes)
  b.onclick = () => {
    theme.choose(b.dataset.theme);
    showTheme();
  };
showTheme();
$('instant').onchange = () => {
  if ($('instant').checked) preview();
  else {
    compared.clear();
    hidePreview();
    arrange();
  }
};

$('build').onclick = rebuild;
$('reset').onclick = () => {
  setSizes(committedSizes());
  sizesChanged();
}; // every size back to the last commit
$('save').onclick = () => {
  page.queue = page.queue.then(async () => {
    const edits = unsaved();
    page.notice = '';
    if (edits.length && (await saveNumbers(edits))) keepHistory([...page.history.undo, edits], []);
    drawCode();
    drawSizes();
  });
};
