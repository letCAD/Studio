// The cases of an enum, listed over a size's name on the model: a click tries one and closes the
// list, the arrow keys try them one after the other, and Escape takes them back
import { changeSizes, inputs } from './sizes.js';

let shown; // the open list

// anchor gives the box of the name it is about
export function pickOnModel(key, anchor) {
  shown?.close();
  const { choices, names, label } = inputs.get(key),
    box = anchor(),
    was = Number(inputs.get(key).number.value);
  if (!box) return;
  const list = Object.assign(document.createElement('div'), { id: 'pick-on-model', className: 'menu' });
  list.setAttribute('role', 'listbox');
  list.setAttribute('aria-label', label);
  // the panel makes its sizes anew when the code changes, so each is looked up when it is needed
  const pick = value => {
    const now = inputs.get(key);
    if (now && Number(now.number.value) !== value) changeSizes({ [key]: value });
    draw();
  };
  const draw = () => {
    for (const [i, b] of [...list.children].entries())
      b.setAttribute('aria-selected', String(choices[i] === Number(inputs.get(key)?.number.value)));
  };
  for (const value of choices) {
    const b = Object.assign(document.createElement('button'), { type: 'button', textContent: names[value] });
    b.setAttribute('role', 'option');
    b.onclick = () => {
      close();
      pick(value);
    };
    list.append(b);
  }
  const close = () => {
    list.remove();
    removeEventListener('pointerdown', outside, true);
    shown = undefined;
  };
  const outside = e => {
    if (!list.contains(e.target)) close();
  };
  list.onkeydown = e => {
    const step = { ArrowDown: 1, ArrowUp: -1 }[e.key],
      buttons = [...list.querySelectorAll('button')];
    if (e.key === 'Escape') {
      close();
      pick(was);
    } else if (e.key === 'Tab') close();
    else if (step) {
      const next = Math.max(0, Math.min(buttons.length - 1, buttons.indexOf(document.activeElement) + step));
      buttons[next].focus();
      pick(choices[next]);
    } else return;
    if (e.key !== 'Tab') e.preventDefault();
    e.stopPropagation(); // Escape is for the list only
  };
  document.body.append(list);
  draw();
  list.style.left = `${Math.max(8, Math.min(box.left, innerWidth - list.offsetWidth - 8))}px`;
  list.style.top = `${Math.max(8, Math.min(box.bottom + 4, innerHeight - list.offsetHeight - 8))}px`;
  addEventListener('pointerdown', outside, true);
  shown = { close };
  /** @type {HTMLElement} */ (list.querySelector('[aria-selected=true]') ?? list.firstElementChild).focus();
}
