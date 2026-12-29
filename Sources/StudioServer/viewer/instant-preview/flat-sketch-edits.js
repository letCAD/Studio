// Changes made on the flat sketch: a rule for the sides picked, and a size clicked
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { showCode } from '../code/code-pane.js';
import { unsavedFiles } from '../code/editor.js';
import { editPlace } from '../code/number-field.js';
import { keepHistory, saveLines } from '../editing/history.js';
import { declaration, ruled } from './flat-sketch.js';
import { flatSketch } from '../tools.js';
import { toggleCode } from '../view/panels.js';

// a rule for the sides picked on the sketch, written at the end of its rules; says what went wrong, if anything
export async function addRule(rule, sides) {
  if (unsavedFiles.size || page.editing) return 'Save the code you are typing first';
  const { file } = sides[0],
    lines = page.code.get(file)?.split('\n');
  const { shown: at, ...place } = (lines && ruled(sides, lines, rule)) || {};
  if (at === undefined) return 'No place found for it in the code';
  const edit = { lines: true, file, ...place };
  if (!(await saveLines(edit, 'added'))) return page.notice;
  keepHistory([...page.history.undo, edit], []);
  lines.splice(edit.at, edit.remove.length, ...edit.insert);
  page.code.set(file, lines.join('\n'));
  toggleCode(true);
  showCode(file, lines[at].trim(), at);
  flatSketch.late('Compiling your code…');
}
export function lookFromSketch(file, line) {
  const text = page.code.get(file)?.split('\n')[line - 1]?.trim(); // as it was compiled; found again in what is typed since
  if (text) {
    toggleCode(true);
    showCode(file, text, line - 1);
  }
}

// a size clicked on the sketch: the line that sets it is shown in the code, and its number is typed on the sketch
export function editFromSketch({ name, number, file, line, column, value, over, anchor, hold }) {
  let at = name ? undefined : { file, line: line - 1, column, old: number };
  if (name && page.code.has(file)) {
    const here = declaration(page.code.get(file).split('\n'), line - 1, name);
    if (here) at = { file, ...here };
    else {
      // in another file: its type's other half, or outside any type. Only when no two have it
      const others = [...page.code].flatMap(([other, text]) =>
        text.split('\n').flatMap((l, n) => {
          const found =
            new RegExp(`\\b(let|var)\\s[^/]*(?<![\\p{L}\\p{N}_.])${name}\\s*[:=]`, 'u').test(l) &&
            declaration(l.split('\n'), 0, name);
          return found ? [{ ...found, file: other, line: n }] : [];
        }),
      );
      if (others.length === 1) at = others[0];
    }
  }
  if (!at || !page.code.has(at.file)) return lookFromSketch(file, line);
  editPlace({ at, name, value, over, anchor, hold, within: $('drawn') });
}
