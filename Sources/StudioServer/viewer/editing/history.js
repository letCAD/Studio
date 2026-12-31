// The undo history: what was changed in the code, step by step, and its way back
import { page } from '../page.js';
import { post } from '../helpers.js';
import { drawCode } from '../code/code-pane.js';
import { saveFile, unsavedFiles } from '../code/editor.js';
import { saveNumbers, unsaved } from '../code/numbers.js';
import { expectNothing, expectStep } from '../code/step-back.js';
import { keepMove, renamed, sayDeleted, sayShortly } from './parts.js';
import { writeTimer } from '../model/sizes.js';
import { templatesStepped } from '../model/templates.js';
import { asker, tester } from '../tools.js';
import { isolate } from '../view/selection.js';

// what is typed or tried here goes into the files first, so that nothing is lost; gives what is wrong, or nothing
export async function saveAll() {
  page.notice = '';
  for (const name of [...unsavedFiles.keys()]) if (!(await saveFile(name))) return page.notice;
  clearTimeout(writeTimer);
  const edits = unsaved();
  if (edits.length) {
    if (!(await saveNumbers(edits))) return page.notice;
    keepHistory([...page.history.undo, edits], []);
  }
  await tester.allSaved();
}

async function stepRename(step, back) {
  const not =
    !step.asked && !step.added && !step.bevel && !step.deleted && !step.refers && !step.moved
      ? 'Not renamed'
      : back
        ? 'Not undone'
        : 'Not redone';
  const typed = step.edits.map(e => (back ? (e.to ?? e.file) : e.file).split('/').pop()).find(f => unsavedFiles.has(f));
  if (typed) {
    page.notice = `Save or discard what you typed in ${typed} first`;
    return false;
  }
  await tester.allSaved();
  if (step.at) expectStep(step.at.owner, step.at.step, back);
  const turned = o => (back ? Object.fromEntries(Object.entries(o ?? {}).map(([a, b]) => [b, a])) : o);
  const reply = await post('/edits', { edits: step.edits, parts: turned(step.parts), back }).catch(() => undefined);
  if (!reply?.ok) {
    expectNothing();
    page.notice = !reply
      ? `${not}, the builder isn't running`
      : reply.status === 409
        ? `${not}: ${await reply.text()}`
        : `${not}, restart the viewer first`;
    return false;
  }
  page.added = back ? step.deleted : step.added;
  renamed({
    parts: turned(step.parts),
    labels: turned(step.labels),
    files: turned(step.files),
    type: step.type && (back ? [...step.type].reverse() : step.type),
  });
  if (step.asked) asker.moved(step.asked, !back);
  if (step.moved)
    await keepMove(
      step.moved.parts,
      step.moved.by.map(d => (back ? -d : d)),
    );
  if (step.deleted && back) sayShortly(`Brought back ${step.deleted.what ?? step.deleted.label}`);
  else if (step.deleted) {
    if (page.isolated) isolate();
    await sayDeleted(
      step.deleted.shows,
      `Deleted ${step.deleted.what ?? step.deleted.label}. ${keys('⌘Z')} brings it back`,
    );
  }
  return true;
}

export function keepHistory(undo, redo) {
  page.history = { undo: undo.slice(-100), redo };
  sessionStorage.setItem('edits', JSON.stringify(page.history));
}

export async function stepHistory(back) {
  const { undo, redo } = page.history;
  const edits = (back ? undo : redo).at(-1); // what was saved in one go
  if (!edits) return;
  page.notice = '';
  const saved = edits.renamed
    ? await stepRename(edits, back)
    : edits.lines
      ? await saveLines(back ? { ...edits, remove: edits.insert, insert: edits.remove } : edits)
      : await saveNumbers(back ? edits.map(e => ({ ...e, old: e.new, new: e.old })) : edits);
  if (!saved && !page.notice.includes('changed')) return; // can be tried again
  if (!saved) return back ? keepHistory(undo.slice(0, -1), redo) : keepHistory(undo, redo.slice(0, -1));
  if (back) keepHistory(undo.slice(0, -1), [...redo, edits]);
  else keepHistory([...undo, edits], redo.slice(0, -1));
  if (edits.renamed) return;
  if (edits.lines) {
    tester.undone();
    [page.shownFile, page.shownLine] = [edits.file, undefined];
    return;
  } // the code comes back changed
  templatesStepped();
  const at = edits.find(e => e.file === page.shownFile) ?? edits[0];
  [page.shownFile, page.shownLine] = [at.file, page.code.get(at.file).split('\n')[at.line]];
  drawCode('.on');
}

// lines put back as the last commit had them; one step of the history, like a saved number
export async function saveLines(edit, done = 'reverted') {
  page.notice = '';
  const reply = await post('/lines', edit).catch(() => undefined);
  if (!reply?.ok)
    page.notice = `Not ${done}, ${!reply ? "the builder isn't running" : reply.status === 409 ? 'the code changed in the meantime' : 'restart the viewer first'}`;
  return !!reply?.ok;
}
export async function revert(file, hunk) {
  page.notice = '';
  const edit = {
    lines: true,
    file,
    at: hunk.at,
    remove: page.code
      .get(file)
      .split('\n')
      .slice(hunk.at, hunk.at + hunk.count),
    insert: hunk.old,
  };
  if (await saveLines(edit)) keepHistory([...page.history.undo, edit], []);
}
