// The colours of parts and layers. Those in the Swift files come from the server without a build, and are changed there
import { page } from '../page.js';
import { hex } from '../helpers.js';
import { drawCode } from '../code/code-pane.js';
import { saveNumbers } from '../code/numbers.js';
import { keepHistory } from '../editing/history.js';
import { tintSizes } from './sizes.js';
import { drawSelection } from '../view/selection.js';

// which mark paints each part and layer comes from the server (Code2CADCore's ColorAssignment); the page keeps the values
const markOf = key => (key === undefined ? undefined : page.codeColors.find(c => c.key === key));
const partColor = name => markOf(page.workedOut.colors.parts[name]);
// a colour in the code for the part, then code2cad.json's for the part, then the layer's in the code, then in code2cad.json
export function tintOf(name, json, group) {
  const mark = partColor(name);
  return mark ? hex(mark.value) : (json ?? group.color);
}

export function setColors(colors) {
  if (page.choosing || JSON.stringify(colors) === JSON.stringify(page.codeColors)) return;
  page.codeColors = colors;
  paintColors();
}

// the pieces and the layer swatches; a layer's picker changes its own mark, or the one all its parts share
export function paintColors() {
  for (const p of page.pieces) p.tint = tintOf(p.name, p.json, p.group);
  for (const g of page.groups) {
    if (!g.swatch) continue;
    const mine = page.pieces.filter(p => p.group === g);
    g.row.querySelector('span').title =
      mine.length === 1 ? 'Double-click to rename' : 'To rename one of these parts, right-click it on the model';
    g.mark = markOf(page.workedOut.colors.layers[g.label]);
    const shown = g.mark ? hex(g.mark.value) : (mine[0]?.tint ?? g.color);
    g.shown = `#${shown.toString(16).padStart(6, '0')}`;
    g.swatch.style.background = g.shown;
    g.swatch.classList.toggle('editable', !!g.mark);
    g.picker.hidden = !g.mark;
    if (g.mark && !page.choosing) g.picker.value = g.mark.value.toLowerCase();
    g.swatch.title = g.mark
      ? `Colour, saved to ${g.mark.file}`
      : 'Give it a colour in the code to change it here: let color = "#5b8ec4"';
  }
  drawSelection();
  tintSizes();
}

export async function pickColor(g, value, save) {
  const mark = g.mark;
  if (!mark) return;
  const old = page.choosing?.old ?? mark.value;
  page.choosing ??= { old };
  mark.value = value;
  paintColors();
  if (!save) return;
  page.choosing = undefined;
  if (value.toLowerCase() === old.toLowerCase()) return;
  page.notice = '';
  const edit = { file: mark.file, line: mark.line, column: mark.column, old, new: value };
  if (await saveNumbers([edit])) keepHistory([...page.history.undo, [edit]], []);
  else {
    mark.value = old;
    paintColors();
  }
}

// a colour in the code, changed with the system's picker: shown while picking, saved when it closes
export function pickCodeColor(q, line) {
  const file = page.shownFile,
    column = Number(q.dataset.column),
    old = q.dataset.value;
  const mark = page.codeColors.find(c => c.file === file && c.line === line && c.column === column);
  const input = Object.assign(document.createElement('input'), {
    type: 'color',
    value: old.toLowerCase(),
    ariaLabel: 'Colour',
  });
  const chip = q.querySelector('b').getBoundingClientRect();
  input.style.cssText = `position:fixed;left:${chip.left}px;top:${chip.bottom}px;width:1px;height:1px;opacity:0;border:0;padding:0`;
  document.body.append(input);
  const cased = v => (old === old.toUpperCase() ? v.toUpperCase() : v.toLowerCase());
  const show = v => {
    q.querySelector('b').style.background = v;
    if (mark) {
      page.choosing ??= { old };
      mark.value = cased(v);
      paintColors();
    }
  };
  input.oninput = () => show(input.value);
  let done = false;
  const finish = async () => {
    if (done) return;
    done = true;
    input.remove();
    page.choosing = undefined;
    const value = cased(input.value);
    if (value === old) {
      if (mark) {
        mark.value = old;
        paintColors();
      }
      return;
    }
    page.notice = '';
    const edit = { file, line, column, old, new: value };
    if (await saveNumbers([edit])) keepHistory([...page.history.undo, [edit]], []);
    else {
      if (mark) {
        mark.value = old;
        paintColors();
      }
      show(old);
    }
    drawCode();
  };
  input.onchange = finish;
  input.onblur = () => setTimeout(finish, 0);
  setTimeout(() => addEventListener('pointerdown', finish, { once: true, capture: true })); // the picker closed without a change
  try {
    input.showPicker();
  } catch {
    input.click();
  }
}
