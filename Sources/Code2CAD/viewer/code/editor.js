// The whole file, typed in a textarea over the painted lines: always there, like Xcode
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { drawCode } from './code-pane.js';
import { editNumber } from './number-field.js';
import { colorCode, paintLine } from './paint-code.js';
import { stepHistory } from '../editing/history.js';
import { pickCodeColor } from '../model/colours.js';
import { preview } from '../instant-preview/show-preview.js';
import { codeSteps } from '../tools.js';

export const unsavedFiles = new Map(); // file name: { base: the file when typing started, text }

export const editor = Object.assign(document.createElement('textarea'), {
  id: 'editor',
  spellcheck: false,
  wrap: 'off',
  ariaLabel: 'Code',
});
editor.setAttribute('autocapitalize', 'off');
editor.setAttribute('autocomplete', 'off');
editor.setAttribute('autocorrect', 'off');
// what fits at the caret comes from the server (Code2CADCore's Completion), which reads the LetCAD library and the model's files
const completion = codeEditing.attach(editor, {
  complete: (text, caret) =>
    post('/complete', { file: editor.dataset.file ?? '', text, caret }).then(r => (r.ok ? r.json() : null)),
});

function showBar() {
  const draft = page.code.has(page.shownFile) && unsavedFiles.has(page.shownFile);
  $('code-bar').hidden = !draft;
  if (!draft) page.saveFailed = false;
  $('code-bar').querySelector('span').textContent = page.saveFailed
    ? 'Not saved, see the message above'
    : keys('Not saved, ⌘S or click away to save');
}
export function placeEditor() {
  showBar();
  if (!page.code.has(page.shownFile)) {
    completion.reset();
    return editor.remove();
  } // read-only files
  const text = unsavedFiles.get(page.shownFile)?.text ?? page.code.get(page.shownFile);
  const sameFile = editor.dataset.file === page.shownFile;
  if (!sameFile || editor.value !== text) {
    editor.value = text; // also empties the textarea's own undo
    page.hasTyped = false;
    completion.reset();
  }
  editor.dataset.file = page.shownFile;
  sizeEditor();
  if (!editor.isConnected) $('source').append(editor);
  if (page.typingAt && sameFile && document.activeElement !== editor) editor.focus({ preventScroll: true });
  if (
    page.typingAt &&
    sameFile &&
    (editor.selectionStart !== page.typingAt[0] || editor.selectionEnd !== page.typingAt[1])
  )
    editor.setSelectionRange(.../** @type {[number, number]} */ (page.typingAt));
}
function sizeEditor() {
  const lines = editor.value.split('\n');
  editor.style.setProperty('--rows', lines.length);
  editor.style.setProperty('--cols', Math.max(...lines.map(l => l.length)) + 2);
}
// only the lines are painted again, so the textarea keeps its caret
export function paintTyped() {
  const rows = editor.value
    .trimEnd()
    .split('\n')
    .map((text, i) => {
      const row = document.createElement('div');
      row.innerHTML = paintLine(text, i);
      return row;
    });
  for (const old of $('source').querySelectorAll(':scope > div')) old.remove();
  $('source').prepend(...rows);
  sizeEditor();
}
editor.addEventListener('input', () => {
  page.hasTyped = true;
  const file = editor.dataset.file,
    base = unsavedFiles.get(file)?.base ?? page.code.get(file);
  if (editor.value === base) unsavedFiles.delete(file);
  else unsavedFiles.set(file, { base, text: editor.value });
  paintTyped();
  colorCode();
  const tab = [...$('files').children].find(b => b.dataset.file === file);
  tab?.classList.toggle('unsaved', unsavedFiles.has(file));
  showBar();
  preview(true);
});
editor.addEventListener('keydown', e => {
  if (!(e.metaKey || e.ctrlKey) || e.altKey) return;
  const key = e.key.toLowerCase();
  if (key === 's') {
    e.preventDefault();
    saveFile();
  } else if (key === 'z' && !page.hasTyped && !unsavedFiles.has(editor.dataset.file)) {
    // nothing typed to undo: the saved changes, like elsewhere
    e.preventDefault();
    page.queue = page.queue.then(() => stepHistory(!e.shiftKey));
  }
});
// a click on a number, with nothing typed in the file, opens it with its slider as before
editor.addEventListener('click', e => {
  if (
    e.shiftKey ||
    e.metaKey ||
    e.ctrlKey ||
    e.altKey ||
    e.detail > 1 ||
    editor.selectionStart !== editor.selectionEnd ||
    unsavedFiles.has(editor.dataset.file)
  )
    return;
  const lines = editor.value.slice(0, editor.selectionStart).split('\n');
  const column = lines.at(-1).length;
  const row = $('source').children[lines.length - 1];
  const number = [...(row?.querySelectorAll('var') ?? [])].find(v => {
    const at = Number(v.dataset.column);
    return column >= at && column <= at + (v.dataset.file ?? v.textContent).length;
  });
  const color = [...(row?.querySelectorAll('q.color') ?? [])].find(q => {
    const at = Number(q.dataset.column);
    return column >= at - 1 && column <= at + 7;
  });
  if (color) return pickCodeColor(color, Number(lines.length - 1));
  if (!number) return;
  page.typingAt = null;
  editor.remove(); // the number's own field takes the click; the textarea comes back when it closes
  editNumber(number);
});

export async function saveFile(file = page.shownFile) {
  const draft = unsavedFiles.get(file);
  if (!draft) return true;
  page.notice = '';
  const reply = await post('/text', { file, old: draft.base, new: draft.text }).catch(() => undefined);
  if (!reply?.ok) {
    page.notice = !reply
      ? "Not saved, the builder isn't running"
      : reply.status === 409
        ? `Not saved, ${file} changed on disk since you started typing: copy your text, then Discard`
        : 'Not saved, restart the viewer first';
    page.saveFailed = true;
    showBar();
    return false;
  }
  if (unsavedFiles.get(file) === draft) unsavedFiles.delete(file); // unless typed into meanwhile
  if (!unsavedFiles.size) page.typedShown = false; // the build that is coming has them
  page.code.set(file, draft.text);
  drawCode();
  return true;
}
// clicking anywhere else saves, except the bar's own buttons
editor.addEventListener('blur', e => {
  const file = editor.dataset.file;
  if (!editor.isConnected || $('code-bar').contains(e.relatedTarget) || !unsavedFiles.has(file)) return;
  saveFile(file);
});
$('save-code').onclick = () => saveFile();
$('discard-code').onclick = () => {
  unsavedFiles.delete(page.shownFile);
  drawCode();
  codeSteps.refresh();
  preview(true);
  editor.focus({ preventScroll: true });
};
addEventListener('beforeunload', e => {
  if (unsavedFiles.size) e.preventDefault();
});
