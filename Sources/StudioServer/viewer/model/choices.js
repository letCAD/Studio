// A size that can only be one of a few values
import { sizeID } from './sizes.js';

// a size that can only be one of a few values: buttons side by side, or a menu when there are many
export const choiceText = n => String(Number(n));
export function choicePicker(v, choose) {
  const text = c => v.names?.[c] ?? choiceText(c); // an enum's case has a name
  const many = v.names
    ? v.names.length > 4 || v.names.join('').length + 3 * v.names.length > 30
    : v.choices.length > 6 || v.choices.some(c => choiceText(c).length > 5);
  let shown = []; // the values on offer: the choices, and the current value when the code has another one
  let element;
  if (many) {
    element = Object.assign(document.createElement('select'), { id: sizeID(v) });
    element.onchange = () => choose(Number(element.value));
  } else {
    element = Object.assign(document.createElement('div'), { className: 'segments', role: 'radiogroup' });
    element.setAttribute('aria-label', v.label);
    element.onkeydown = e => {
      // arrows move between the choices, like radio buttons
      const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!step) return;
      e.preventDefault();
      const buttons = [...element.children],
        at = buttons.indexOf(document.activeElement);
      const next = buttons[Math.min(buttons.length - 1, Math.max(0, at + step))];
      next?.focus();
      next?.click();
    };
  }
  const draw = value => {
    const values =
      v.choices.includes(value) || !Number.isFinite(value) ? v.choices : [...v.choices, value].sort((a, b) => a - b);
    if (String(values) !== String(shown)) {
      shown = values;
      element.replaceChildren(
        ...values.map(c => {
          const off = !v.choices.includes(c); // only written in the code, not one of the choices
          if (many)
            return Object.assign(document.createElement('option'), {
              value: c,
              textContent: text(c) + (off ? ' (not a choice)' : ''),
            });
          const b = Object.assign(document.createElement('button'), {
            type: 'button',
            textContent: text(c),
            className: off ? 'off' : '',
          });
          b.setAttribute('role', 'radio');
          if (off) b.title = 'In the code, but not one of the choices';
          b.onclick = () => choose(c);
          return b;
        }),
      );
    }
    if (many) element.value = value;
    else
      [...element.children].forEach((b, i) => {
        const on = values[i] === value;
        b.setAttribute('aria-checked', on);
        b.tabIndex = on || (!values.includes(value) && i === 0) ? 0 : -1;
      });
  };
  return { element, draw };
}
