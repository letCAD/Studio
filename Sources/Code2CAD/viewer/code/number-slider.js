// What opens under a number of the code that is a size: its slider, or its choices
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { choiceText } from '../model/choices.js';
import { drawSizes, sizesChanged } from '../model/sizes.js';

// a size's slider under its number in the code: dragging tries the value like the panel's slider, closing saves it to the code
export function codeSlider(size, input, fit) {
  /** @type {any} */
  const pop = Object.assign(document.createElement('div'), { id: 'code-slider' });
  const range = size.slider.cloneNode();
  range.value = size.slider.value;
  const was = size.number.value; // the slider rounds to its step, the number doesn't
  const end = text => Object.assign(document.createElement('small'), { textContent: text });
  pop.append(end(range.min), range, end(range.max));
  const send = type => size.slider.dispatchEvent(new Event(type));
  range.oninput = () => {
    input.value = size.slider.value = range.value;
    fit();
    send('input');
  };
  range.onchange = () => send('change');
  pop.addEventListener(
    'pointerdown',
    () => {
      pop.held = true;
    },
    true,
  );
  const release = () => {
    if (!pop.held) return;
    pop.held = false;
    input.focus();
  };
  addEventListener('pointerup', release, true);
  addEventListener('pointercancel', release, true);
  pop.follow = () => {
    const n = Number(input.value.replace(',', '.'));
    if (Number.isFinite(n)) range.value = n;
  };
  const place = () => {
    const at = input.getBoundingClientRect();
    Object.assign(pop.style, {
      left: `${Math.max(8, Math.min(at.left - 8, innerWidth - pop.offsetWidth - 8))}px`,
      top: `${at.bottom + 6}px`,
    });
  };
  $('source').addEventListener('scroll', place);
  pop.close = keep => {
    pop.remove();
    removeEventListener('pointerup', release, true);
    removeEventListener('pointercancel', release, true);
    $('source').removeEventListener('scroll', place);
    if (!keep && size.number.value !== was) {
      size.number.value = size.slider.value = was;
      drawSizes();
      sizesChanged();
    } // Escape takes the try back
  };
  document.body.append(pop);
  requestAnimationFrame(place);
  return pop;
}

// a size's choices under its number in the code: a click tries the value, closing saves it to the code
export function codeChoices(size, input, fit) {
  /** @type {any} */
  const pop = Object.assign(document.createElement('div'), { id: 'code-slider', className: 'segments' });
  const was = size.number.value;
  const draw = () =>
    [...pop.children].forEach(b =>
      b.setAttribute('aria-checked', Number(b.textContent) === Number(input.value.replace(',', '.'))),
    );
  for (const c of size.choices) {
    const b = Object.assign(document.createElement('button'), {
      type: 'button',
      textContent: choiceText(c),
      tabIndex: -1,
    });
    b.setAttribute('role', 'radio');
    b.onclick = () => {
      input.value = choiceText(c);
      fit();
      draw();
      page.edited = true;
      size.number.value = size.slider.value = c;
      drawSizes();
      sizesChanged();
      input.focus();
    };
    pop.append(b);
  }
  pop.addEventListener('pointerdown', e => e.preventDefault()); // keeps the focus in the number
  pop.follow = draw;
  const place = () => {
    const at = input.getBoundingClientRect();
    Object.assign(pop.style, {
      left: `${Math.max(8, Math.min(at.left - 8, innerWidth - pop.offsetWidth - 8))}px`,
      top: `${at.bottom + 6}px`,
    });
  };
  $('source').addEventListener('scroll', place);
  pop.close = keep => {
    pop.remove();
    $('source').removeEventListener('scroll', place);
    if (!keep && size.number.value !== was) {
      size.number.value = size.slider.value = was;
      drawSizes();
      sizesChanged();
    } // Escape takes the try back
  };
  draw();
  document.body.append(pop);
  requestAnimationFrame(place);
  return pop;
}
