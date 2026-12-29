// The cut through the model, and the tools beside it that open with their settings
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { arrange } from './pieces.js';

// each opens what it is set with, beside it. The cut is there as long as its own is open
export const toolButton = name => document.querySelector(`#tools [data-tool=${name}]`);
export function openTool(name, open) {
  toolButton(name).setAttribute('aria-expanded', open);
  $(`${name}-tool`).hidden = !open;
  if (name === 'cut') arrange();
}
for (const button of document.querySelectorAll('#tools [data-tool]'))
  button.onclick = () => openTool(button.dataset.tool, button.getAttribute('aria-expanded') !== 'true');
// past all the icons, which are in more than one column in a low window
new ResizeObserver(() => {
  const strips = [...$('right').children].map(e => e.getBoundingClientRect());
  $('set').style.right = `${strips[0].right - Math.min(...strips.map(r => r.left)) + 8}px`;
}).observe($('right'));

$('cut').oninput = $('axis').onchange = arrange;

// the cut's segmented control keeps a value like the select it replaces
let cutAxis = 'x';
Object.defineProperty($('axis'), 'value', { get: () => ($('cut-tool').hidden ? '' : cutAxis) });
for (const button of $('axis').querySelectorAll('button'))
  button.onclick = () => {
    if (cutAxis === button.dataset.axis) page.flipped = !page.flipped; // the chosen cut again shows the other side
    cutAxis = button.dataset.axis;
    for (const b of $('axis').querySelectorAll('button')) b.setAttribute('aria-checked', b === button);
    $('axis').dispatchEvent(new Event('change'));
  };
