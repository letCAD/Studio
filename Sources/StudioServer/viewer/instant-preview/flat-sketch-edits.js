// What the flat sketch asks the server of its code, and the changes made on it: a rule for the sides picked, and a size clicked
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { drawCode, showCode } from '../code/code-pane.js';
import { unsavedFiles } from '../code/editor.js';
import { editPlace } from '../code/number-field.js';
import { saveNumbers } from '../code/numbers.js';
import { currentSizes } from '../model/sizes.js';
import { keepHistory } from '../editing/history.js';
import { sayShortly } from '../editing/parts.js';
import { flatSketch } from '../tools.js';

const place = ({ file, line, column }) => (file ? { file, line, column } : null); // an older letCAD doesn't say it for a rule
const placed = side => ({ name: side.name, kind: side.kind, at: place(side) });

// the names behind its sizes and what its sides are called, as { read }, or { problem }
export async function readSketch(sketch) {
  const asked = { sides: sketch.sides.map(placed), rules: sketch.rules.map(place) };
  const reply = await post('/outline', asked).catch(() => undefined);
  if (reply?.ok) return reply.json();
  return { problem: reply?.status === 409 ? await reply.text() : 'Restart the viewer to add rules' };
}

// the sides of a flat step's sketch with the sizes shown, as { sketches, isMore, isOlder }, or { problem }
export async function stepSketch(at) {
  const typed = Object.fromEntries([...unsavedFiles].map(([file, draft]) => [file, draft.text]));
  const reply = await post('/steps/sketch', { at, values: currentSizes(), typed }).catch(() => undefined);
  if (reply?.ok) return reply.json();
  if (!reply) return { problem: "The builder isn't running" };
  return { problem: reply.status === 404 ? 'Restart the viewer to see its sketch' : await reply.text() };
}

// a rule for the sides picked on the sketch, written at the end of its rules; says what went wrong, if anything
export async function addRule(rule, sides, names) {
  if (unsavedFiles.size || page.editing) return 'Save the code you are typing first';
  const { file } = sides[0],
    code = page.code.get(file);
  if (code === undefined) return 'No place found for it in the code';
  page.notice = '';
  const reply = await post('/outline/rule', { sides: sides.map(placed), names, rule, code }).catch(() => undefined);
  if (!reply) return "Not added, the builder isn't running";
  if (!reply.ok) return reply.status === 409 ? reply.text() : 'Not added, restart the viewer first';
  const { at, remove, insert, shown } = (await reply.json()).added;
  keepHistory([...page.history.undo, { lines: true, file, at, remove, insert }], []);
  const lines = code.split('\n');
  lines.splice(at, remove.length, ...insert);
  page.code.set(file, lines.join('\n'));
  showCode(file, lines[shown].trim(), shown);
  flatSketch.late('Compiling your code…');
}
export function lookFromSketch(file, line) {
  const text = page.code.get(file)?.split('\n')[line - 1]?.trim(); // as it was compiled; found again in what is typed since
  if (text) showCode(file, text, line - 1);
}

// a size clicked on the sketch: the line that sets it is shown in the code, and its number is typed on the sketch
export function editFromSketch({ size, piece, value, over, anchor, hold }) {
  const at = piece ? piece.at : size.number,
    line = at && page.code.get(at.file)?.split('\n')[at.line];
  // not clear where it is declared, or typed over a moment ago
  if (line === undefined || (at.old && !line.startsWith(at.old, at.column)))
    return lookFromSketch(size.line.file, size.line.line + 1);
  editPlace({ at, name: piece?.name, value, over, anchor, hold, within: $('drawn') });
}

// a number of a point, typed beside the sketch; tells whether it is written
export async function writeFromSketch(edit) {
  if (unsavedFiles.size || page.editing) {
    sayShortly('Save the code you are typing first');
    return false;
  }
  if (!(await saveNumbers([edit]))) return false;
  keepHistory([...page.history.undo, [edit]], []);
  drawCode();
  return true;
}
