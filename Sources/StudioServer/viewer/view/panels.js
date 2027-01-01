// The panels beside the model: the left one, which shows one thing at a time, and the code, whose edge can be dragged
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { requirements, showsChecks } from '../building/checks.js';
import { codeShown } from '../code/code-pane.js';
import { tester } from '../tools.js';

export const sideButton = name => document.querySelector(`#sides [data-side=${name}]`);
export function showSide(name) {
  if (!$(`side-${name}`).hidden) return;
  for (const b of document.querySelectorAll('#sides button')) {
    b.setAttribute('aria-pressed', b.dataset.side === name);
    $(`side-${b.dataset.side}`).hidden = b.dataset.side !== name;
  }
  tester.turned();
}
// files and tests are there once the server has answered; the one used last is shown again then
export function offerSide(name) {
  if (!sideButton(name).hidden) return;
  sideButton(name).hidden = false;
  if (localStorage.getItem('code2cad.side') === name) showSide(name);
}
for (const b of document.querySelectorAll('#sides button')) {
  b.setAttribute('aria-pressed', b.dataset.side === 'sizes');
  b.onclick = () => {
    localStorage.setItem('code2cad.side', b.dataset.side);
    showSide(b.dataset.side);
  };
}

// a dot on an icon while something behind it fails, as it may not be the one shown
export function markChecks() {
  sideButton('checks').hidden = !showsChecks();
  if (!showsChecks() && !$('side-checks').hidden) showSide('sizes');
  const kinds =
    showsChecks() && page.fit && page.fitList
      ? page.fitList.items.filter(i => page.fit.fits[i.index]).map(i => i.kind)
      : [];
  const bad = kinds.includes('overlap'),
    close = kinds.includes('close'),
    failed = requirements().filter(r => r.status === 'failed').length;
  const button = sideButton('checks');
  button.dataset.mark = bad ? 'bad' : close ? 'close' : '';
  button.setAttribute('aria-label', bad ? 'Fit, parts overlap' : close ? 'Fit, parts are too close' : 'Fit');
  $('no-checks').hidden = !$('fit').hidden;
  sideButton('sizes').dataset.mark = failed ? 'bad' : '';
  sideButton('sizes').setAttribute('aria-label', failed ? 'Sizes, a requirement is not met' : 'Sizes');
  $('constants').querySelector('em').textContent = failed ? `${failed} not met` : '';
}

export function toggleCode(on) {
  document.body.classList.toggle('no-code', !on);
  const button = $('toggle-code'),
    focused = document.activeElement === button;
  (on ? $('code') : document.querySelector('main')).prepend(button); // in the corner of the code, or of the view once the code is hidden
  if (focused) button.focus(); // moving it drops the focus
  button.title = on ? 'Hide code' : 'Show code';
  button.setAttribute('aria-label', button.title);
  button.setAttribute('aria-expanded', on);
  localStorage.setItem('code', on ? 'on' : 'off');
}
$('toggle-code').onclick = () => {
  toggleCode(document.body.classList.contains('no-code'));
  codeShown();
};
toggleCode(localStorage.getItem('code') !== 'off');

export function toggleSide(on) {
  document.body.classList.toggle('no-side', !on);
  const button = $('toggle-side'),
    focused = document.activeElement === button;
  if (on) $('project').append(button);
  else document.querySelector('main').prepend(button);
  if (focused) button.focus();
  button.title = on ? 'Hide left panel' : 'Show left panel';
  button.setAttribute('aria-label', button.title);
  button.setAttribute('aria-expanded', on);
  localStorage.setItem('code2cad.side-panel', on ? 'on' : 'off');
}
$('toggle-side').onclick = () => toggleSide(document.body.classList.contains('no-side'));
toggleSide(localStorage.getItem('code2cad.side-panel') !== 'off');

// drag the code pane's edge: its width side by side, its height when stacked under the view
const grip = $('code-grip'),
  stacked = () => matchMedia('(max-width: 1250px)').matches;
const codeSize = (key, px) => document.body.style.setProperty(`--code-${key}`, px ? `${px}px` : null);
for (const key of ['width', 'height']) codeSize(key, +localStorage.getItem(`code2cad.code-${key}`));
grip.onpointerdown = down => {
  grip.setPointerCapture(down.pointerId);
  document.body.classList.add('resizing');
  document.body.classList.toggle('stacked', stacked());
};
grip.onpointermove = move => {
  if (!grip.hasPointerCapture(move.pointerId)) return;
  const [key, px] = stacked()
    ? ['height', Math.min(Math.max(innerHeight - move.clientY, 120), innerHeight - 200)]
    : ['width', Math.min(Math.max(innerWidth - move.clientX, 280), innerWidth - $('side').offsetWidth - 320)];
  codeSize(key, Math.round(px));
  localStorage.setItem(`code2cad.code-${key}`, Math.round(px));
};
grip.onpointerup = grip.onpointercancel = () => document.body.classList.remove('resizing', 'stacked');
grip.ondblclick = () => {
  const key = stacked() ? 'height' : 'width';
  codeSize(key, 0);
  localStorage.removeItem(`code2cad.code-${key}`);
};
