// A number of the code, typed in a field: in the code itself, or over the model or a sketch
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { drawCode, showCode } from './code-pane.js';
import { editor, unsavedFiles } from './editor.js';
import { codeChoices, codeSlider } from './number-slider.js';
import { placeOf, saveNumbers } from './numbers.js';
import { keepHistory } from '../editing/history.js';
import { writeShape } from '../editing/write-shape.js';
import { inputs } from '../model/sizes.js';
import { preview } from '../instant-preview/show-preview.js';
import { toggleCode } from '../view/panels.js';

// shows a line of the code and opens a field for its number, at = { file, line, column, old } from 0, `old` when it is one, over the
// box that `anchor` gives or under it
/** @param {{ at: any, name?: string, value?: number, over?: boolean, anchor: Function, hold: Function, within: Element }} field */
export function editPlace({ at, name, value, over, anchor, hold, within }) {
  const text = page.code.get(at.file).split('\n')[at.line];
  toggleCode(true);
  showCode(at.file, text.trim(), at.line);
  if (!at.old || !/^\d/.test(at.old) || page.editing || unsavedFiles.size) return; // worked out from others, or there is typed code to save first
  const key = [...inputs.keys()].find(k => {
    const p = placeOf(k);
    return p?.file === at.file && p.line === at.line;
  });
  const size = key && inputs.get(key),
    now = size && Number(size.number.value) !== Number(at.old) ? size.number.value : at.old;
  // the model was given another value than the one written there: changing it would do nothing
  if (value !== undefined && Math.abs(Number(now) - value) > 2e-3) return;
  // two frames: the drawing takes its new width when the code comes in beside it
  requestAnimationFrame(() =>
    requestAnimationFrame(() => {
      const box = anchor(),
        panel = within.getBoundingClientRect();
      if (!box || page.editing) return;
      const field = Object.assign(document.createElement('label'), { className: 'drawn-edit' });
      if (name) field.append(Object.assign(document.createElement('span'), { textContent: `${name} =` }));
      const row = $('source').children[at.line],
        shown = row?.querySelector(`:is(var, b)[data-column="${at.column}"]`);
      openNumber({
        place: { file: at.file, line: at.line, column: at.column, old: at.old },
        shown: now,
        typed: text.includes(': Double = '),
        put(input) {
          field.append(input);
          within.append(field);
          input.style.width = `${input.value.length + 2}ch`;
          const { width, height } = field.getBoundingClientRect();
          const left = box.left + (box.width - width) / 2 - panel.left,
            top = (over ? box.top + (box.height - height) / 2 : box.bottom + 4) - panel.top;
          field.style.left = `${Math.max(6, Math.min(left, panel.width - width - 6))}px`;
          field.style.top = `${Math.max(6, Math.min(top, panel.height - height - 6))}px`;
          hold(true);
        },
        follow(text) {
          if (shown) shown.textContent = text;
        }, // the code says what is typed too
        back(input, text) {
          if (shown) shown.textContent = text;
          field.remove();
          hold(false);
        },
      });
    }),
  );
}

export function editNumber(number) {
  const shown = number.textContent;
  const old = number.dataset.file ?? shown; // in the file
  const place = {
    file: page.shownFile,
    line: [...$('source').children].indexOf(number.closest('div')),
    column: Number(number.dataset.column),
    old,
  };
  openNumber({
    place,
    shown,
    typed: number.closest('div').textContent.includes(': Double = '),
    put: input => number.replaceWith(input),
    back: (input, text) => {
      number.textContent = text;
      input.replaceWith(number);
    },
    naming: true,
  });
}

// a number of the code that isn't a size yet: a button under it to give it a name, there once the server says that it can have one
function codeName(place, input, done) {
  /** @type {any} */
  const pop = Object.assign(document.createElement('div'), { id: 'code-slider', hidden: true });
  const button = Object.assign(document.createElement('button'), {
    type: 'button',
    textContent: 'Create variable…',
    title: 'Gives this number a name and a slider, such as var rounding = 3',
  });
  pop.append(button);
  post('/name', place)
    .then(async reply => {
      if (reply.ok && pop.isConnected) {
        pop.look = await reply.json();
        pop.hidden = false;
        put();
      }
    })
    .catch(() => {});
  pop.addEventListener(
    'pointerdown',
    () => {
      pop.held = true;
    },
    true,
  );
  button.onclick = async () => {
    const at = input.getBoundingClientRect();
    await done();
    nameNumber(place, pop.look, at);
  };
  pop.follow = () => {};
  const put = () => {
    const at = input.getBoundingClientRect();
    Object.assign(pop.style, {
      left: `${Math.max(8, Math.min(at.left - 8, innerWidth - pop.offsetWidth - 8))}px`,
      top: `${at.bottom + 6}px`,
    });
  };
  const release = e => {
    if (!pop.contains(e.target)) pop.held = false;
  };
  addEventListener('pointerup', release, true);
  $('source').addEventListener('scroll', put);
  pop.close = () => {
    pop.remove();
    removeEventListener('pointerup', release, true);
    $('source').removeEventListener('scroll', put);
  };
  document.body.append(pop);
  return pop;
}

// asks for the name, and whether the same number elsewhere in the struct is the same size
async function nameNumber(place, look, at) {
  const element = (tag, props, ...children) => {
    const e = Object.assign(document.createElement(tag), props);
    e.append(...children);
    return e;
  };
  const reply = await post('/name', place).catch(() => undefined); // as it is now, if another number was typed first
  if (reply?.ok) look = await reply.json();
  const input = element('input', { value: look.name, ariaLabel: 'Name', spellcheck: false, autocapitalize: 'off' });
  const slider = element('input', { type: 'checkbox', checked: Number(place.old) !== 0 }),
    problem = element('p', { className: 'bad', role: 'status', hidden: true });
  const others = look.others.map(o => ({ place: o.place, box: element('input', { type: 'checkbox' }), text: o.text }));
  const create = element('button', { type: 'submit' });
  const form = element(
    'form',
    { id: 'name-it', ariaLabel: 'Create variable' },
    element(
      'div',
      {},
      input,
      element('label', { title: 'A variable, with a slider. Without it, a constant: a let' }, slider, ' Slider'),
      create,
    ),
    ...(look.known.length
      ? [
          element(
            'div',
            {},
            element('span', { textContent: `Or is it ${look.owner}’s` }),
            ...look.known.map(name =>
              element('button', {
                type: 'button',
                textContent: name,
                onclick() {
                  input.value = name;
                  known();
                  input.focus();
                },
              }),
            ),
          ),
        ]
      : []),
    ...(others.length
      ? [
          element(
            'fieldset',
            {},
            element('legend', { textContent: 'Is it the same size here?' }),
            ...others.map(o =>
              element(
                'label',
                {},
                o.box,
                element('small', { textContent: o.place.line + 1 }),
                element('code', { textContent: o.text, title: o.text }),
              ),
            ),
          ),
        ]
      : []),
    problem,
  );
  const known = () => {
    const used = (slider.closest('label').hidden = look.known.includes(input.value.trim()));
    create.textContent = used ? 'Use it' : slider.checked ? 'Create variable' : 'Create constant';
  };
  const close = () => {
    form.remove();
    removeEventListener('pointerdown', outside, true);
  };
  const outside = e => {
    if (!form.contains(e.target)) close();
  };
  form.onkeydown = e => {
    if (e.key === 'Escape') {
      e.stopPropagation();
      close();
    }
  };
  input.oninput = slider.onchange = known;
  let busy = false;
  form.onsubmit = async e => {
    e.preventDefault();
    if (busy) return;
    busy = true;
    const wrong = await writeShape('/name', {
      ...place,
      name: input.value.trim(),
      slider: slider.checked && !look.known.includes(input.value.trim()),
      also: others.filter(o => o.box.checked).map(o => o.place),
    });
    busy = false;
    if (!wrong) return close();
    [problem.textContent, problem.hidden] = [wrong, false];
  };
  known();
  document.querySelector('#name-it')?.remove();
  document.body.append(form);
  Object.assign(form.style, {
    left: `${Math.max(8, Math.min(at.left - 8, innerWidth - form.offsetWidth - 8))}px`,
    top: `${Math.max(8, Math.min(at.bottom + 6, innerHeight - form.offsetHeight - 8))}px`,
  });
  addEventListener('pointerdown', outside, true);
  input.select();
}

// a number of the code, typed in a field that `put` places and `back` takes away, with the text to show in its place.
// place: { file, line, column, old }, old as the file has it; typed: it says it is a Double; follow is told what is typed
/** @param {{ place: any, shown: string, typed: boolean, put: Function, back: Function, follow?: Function, naming?: boolean }} field */
function openNumber({ place, shown, typed, put, back, follow, naming }) {
  const { old } = place;
  const input = Object.assign(document.createElement('input'), {
    value: shown,
    inputMode: 'decimal',
    ariaLabel: `New value for ${shown}`,
  });
  const fit = () => {
    input.style.width = `${input.value.length + 2}ch`;
    follow?.(input.value);
    if (page.trying) preview(true);
  };
  const key = [...inputs.keys()].find(k => {
    const p = placeOf(k);
    return p?.file === place.file && p.line === place.line;
  });
  const size = key && inputs.get(key);
  const pop =
    !size && naming
      ? codeName({ file: place.file, line: place.line, column: place.column }, input, () =>
          close(input.value !== shown),
        )
      : !size || size.box
        ? null
        : size.choices
          ? codeChoices(size, input, () => fit())
          : codeSlider(size, input, () => fit());
  let open = true;
  page.editing = true;
  page.notice = '';
  const written = () => {
    const text = input.value.trim().replace(',', '.');
    return old.includes('.') && /^\d+$/.test(text) && !typed ? text + '.0' : text; // else Swift may divide whole numbers
  };
  const isNumber = text => (size?.whole ? /^\d{1,6}$/ : /^\d{1,6}(\.\d{1,6})?$/).test(text);
  // the file with the number as it is now, for the preview; a size's slider that has it already shows it itself
  const attempt = () => {
    const text = written(),
      lines = page.code.get(place.file)?.split('\n');
    if (!lines || text === old || !isNumber(text) || (size && Number(size.number.value) === Number(text))) return;
    const line = lines[place.line];
    lines[place.line] = line.slice(0, place.column) + text + line.slice(place.column + old.length);
    return { file: place.file, text: lines.join('\n') };
  };
  const close = async keep => {
    if (!open) return;
    open = false;
    page.trying = undefined;
    page.typedShown = false;
    pop?.close(keep);
    if (pop) removeEventListener('pointerdown', outside, true);
    const text = written();
    const change = keep && text !== old;
    const valid = isNumber(text);
    if (!change || !valid) preview(true); // back to the code as it is
    back(input, change && valid ? text : shown);
    page.editing = false;
    if (change && !valid)
      page.notice = `"${input.value}" is not a positive ${size?.whole ? 'whole ' : ''}number, the code still says ${old}`;
    if (change && valid) {
      const edit = { ...place, new: text };
      const line = () => page.code.get(place.file).split('\n')[place.line],
        before = line();
      const highlit = page.shownFile === place.file && before.trim() === page.shownLine;
      if (await saveNumbers([edit])) keepHistory([...page.history.undo, [edit]], []);
      if (highlit) {
        page.shownLine = line().trim();
        page.shownNear = [page.shownLine, place.line];
      } // the same line, as it is now
      page.drawLater = true;
    }
    if (page.drawLater || !editor.isConnected) {
      page.drawLater = false;
      drawCode();
    }
  };
  input.oninput = () => {
    fit();
    pop?.follow();
  };
  const inside = e => pop && (pop.held || pop.contains(e.relatedTarget)); // Safari doesn't focus a slider that is pressed
  input.onblur = e => {
    if (!inside(e)) close(input.value !== shown);
  }; // Enter also saves an unchanged slider value
  const outside = e => {
    if (!pop.contains(e.target) && e.target !== input) close(input.value !== shown);
  }; // focus alone misses some clicks
  if (pop) addEventListener('pointerdown', outside, true);
  pop?.addEventListener('keydown', e => {
    if (e.key === 'Escape' || e.key === 'Enter') close(e.key === 'Enter');
  });
  pop?.addEventListener('focusout', e => {
    if (e.relatedTarget !== input && !inside(e)) close(input.value !== shown);
  });
  input.onkeydown = e => {
    if (e.key === 'Enter') close(true);
    if (e.key === 'Escape') close(false);
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return;
    e.preventDefault();
    const digits = input.value.split(/[.,]/)[1]?.length ?? 0; // one step of the last digit
    const next = Number(input.value.replace(',', '.')) + (e.key === 'ArrowUp' ? 1 : -1) * 10 ** -digits;
    if (next >= 0) input.value = next.toFixed(digits);
    fit();
    pop?.follow();
  };
  put(input);
  fit();
  page.trying = attempt;
  input.select();
}
