// A size, a constant or any number of the code pulled on the model
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { drawCode, showCode, showSizeCode } from '../code/code-pane.js';
import { unsavedFiles } from '../code/editor.js';
import { saveNumbers } from '../code/numbers.js';
import { keepHistory } from './history.js';
import { drawSizes, inputs, sizesChanged } from '../model/sizes.js';
import { declaration } from '../instant-preview/flat-sketch.js';
import { preview } from '../instant-preview/show-preview.js';
import { sizeLabels } from '../tools.js';
import { toggleCode } from '../view/panels.js';

// a constant as the code has it now: just saved, it isn't built yet
export function writtenNow(c) {
  const old = page.code.has(c.file) ? declaration(page.code.get(c.file).split('\n'), c.line, c.field)?.old : undefined;
  return old === undefined ? c.value : Number(old);
}

// A size pulled on the model, as its slider would be moved: { from, min, max, whole, to(value), end(keep) }, or nothing when it can't be now
export function pullSize(key) {
  const i = inputs.get(key),
    was = i?.number.value;
  if (!i || page.editing || unsavedFiles.size) return;
  showSizeCode(key);
  const to = value => {
    page.edited = true;
    i.number.value = i.slider.value = value;
    drawSizes();
    preview();
  };
  page.holding = true;
  return {
    from: Number(was),
    min: i.min,
    max: i.max,
    whole: i.whole,
    to,
    end(keep) {
      page.holding = false;
      if (!keep) i.number.value = i.slider.value = was;
      if (keep ? i.number.value !== was : true) sizesChanged();
    },
  };
}

// and a constant, as its number would be typed in the code
export function pullConstant(c) {
  if (page.editing || unsavedFiles.size || !page.code.has(c.file)) return;
  const lines = page.code.get(c.file).split('\n'),
    at = declaration(lines, c.line, c.field);
  if (!at || !/^\d/.test(at.old ?? '')) return;
  return pullWritten(c.key, { file: c.file, line: at.line, column: at.column, old: at.old });
}
// or any number of the code. place: { file, line, column, old }
export function pullWritten(key, place) {
  if (page.editing || unsavedFiles.size || !page.code.has(place.file)) return;
  const lines = page.code.get(place.file).split('\n'),
    at = place,
    line = lines[at.line];
  if (line?.slice(at.column, at.column + at.old.length) !== at.old) return;
  toggleCode(true);
  showCode(at.file, line.trim(), at.line);
  page.editing = true;
  page.notice = '';
  let text = at.old;
  const shownNumber = () => $('source').children[at.line]?.querySelector(`:is(var, b)[data-column="${at.column}"]`);
  const file = () => {
    lines[at.line] = line.slice(0, at.column) + text + line.slice(at.column + at.old.length);
    return { file: at.file, text: lines.join('\n') };
  };
  return {
    from: Number(at.old),
    min: 0.01,
    max: Infinity,
    whole: false,
    to(value) {
      const typed = String(+value.toFixed(6));
      text = Number(at.old) === value ? at.old : at.old.includes('.') && !typed.includes('.') ? `${typed}.0` : typed;
      page.pulled = { key, value };
      page.trying = () => (text === at.old ? undefined : file());
      const number = shownNumber();
      if (number) number.textContent = text;
      sizeLabels.values();
      preview(true);
    },
    async end(keep) {
      page.trying = undefined;
      page.typedShown = false;
      if (keep && text !== at.old) {
        const edit = { ...place, new: text };
        if (await saveNumbers([edit])) keepHistory([...page.history.undo, [edit]], []);
        if (page.shownFile === at.file && line.trim() === page.shownLine) {
          page.shownLine = page.code.get(at.file).split('\n')[at.line].trim();
          page.shownNear = [page.shownLine, at.line];
        }
      } else preview(true);
      page.editing = false;
      page.pulled = undefined;
      page.drawLater = false;
      drawCode();
      sizeLabels.values();
    },
  };
}
