// Changes to whole parts, which the server writes in the code: rename, add, delete, copy, move, or only for reference
import { page } from '../page.js';
import { post, spoken } from '../helpers.js';
import { showCode } from '../code/code-pane.js';
import { unsavedFiles } from '../code/editor.js';
import { loadCode } from '../code/load-code.js';
import { keepHistory, saveAll } from './history.js';
import { drawFolders } from '../model/files.js';
import { openAdvanced } from '../model/sizes.js';
import { edgeRule, tester } from '../tools.js';
import { arrange, placeMoved } from '../view/pieces.js';
import { isolate, select } from '../view/selection.js';

export const newFiles = new Map(); // the model's files with another name, until the code is read again

// gives what is wrong, or nothing
export async function renamePart(part, to) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = await saveAll())) return;
      const reply = await post('/rename', { part, to });
      if (!reply.ok) {
        problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to rename parts';
        return;
      }
      const { rename } = await reply.json();
      if (!rename) return; // the same name
      keepHistory([...page.history.undo, { renamed: true, ...rename }], []);
      page.notice = (rename.notes ?? []).join('. ');
      renamed(rename);
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}

// The files have the new name now, the model when it's built. The page goes on with the same part, file and folds
export function renamed({ parts, labels, files, type }) {
  page.newNames.push({ parts, labels });
  for (const [old, name] of Object.entries(files ?? {})) {
    newFiles.set(old, name);
    if (unsavedFiles.has(old)) {
      unsavedFiles.set(name, unsavedFiles.get(old));
      unsavedFiles.delete(old);
    } // typed since: saving it says that the file changed
  }
  if (type) {
    const [old, name] = type;
    page.shownLine = page.shownLine?.replace(
      new RegExp(`(struct|extension) ${old}(?![\\p{L}\\p{N}_])`, 'u'),
      `$1 ${name}`,
    );
    for (const s of document.querySelectorAll('#sizes > details > summary'))
      if (s.textContent === old) s.textContent = name;
    if (openAdvanced.delete(old)) openAdvanced.add(name);
  }
  for (const g of page.groups) {
    const span = g.row?.querySelector('span');
    if (span) span.title = span.textContent = labels[span.textContent] ?? span.textContent;
  }
  tester.renamed(parts);
  drawFolders();
}

export async function askToAdd(what) {
  const reply = await post('/add', what).catch(() => undefined);
  if (reply?.ok) return reply.json();
  return {
    problem: !reply
      ? "The builder isn't running"
      : reply.status === 409
        ? await reply.text()
        : 'Restart the viewer to add parts',
  };
}

// gives what is wrong, or nothing
export async function addPart(shape, name) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = await saveAll())) return;
      const answer = await askToAdd({ shape, name, right: Math.max(...page.pieces.map(p => p.box.max.x)) });
      if ((problem = answer.problem)) return;
      const { edits, part, file } = answer.added;
      keepHistory(
        [...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, added: { part, file } }],
        [],
      );
      page.added = { part, file };
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}
export function deletePart(part) {
  if (page.shown.report?.focus) return edgeRule.say('Show all parts first, then delete it');
  const label = part.replaceAll(/[-_]/g, ' ').replace(/^./, c => c.toUpperCase());
  const alone = page.isolated;
  page.queue = page.queue
    .then(async () => {
      const problem = await saveAll();
      if (problem) return edgeRule.say(`${label} isn't deleted: ${problem}`);
      if (alone) isolate(); // else only the part that is gone would be built
      const reply = await post('/delete', { part });
      const answer = reply.ok
        ? await reply.json()
        : {
            problem:
              reply.status === 409
                ? await reply.text()
                : 'Restart letcad, then reload: the one running is older than this page',
          };
      if (!answer.deleted) {
        if (alone) isolate(alone);
        edgeRule.say(`${label} isn't deleted. ${answer.problem}`);
        const line = answer.place && page.code.get(answer.place.file)?.split('\n')[answer.place.line - 1];
        if (line) showCode(answer.place.file, line);
        return;
      }
      const { edits, files, type, shows, parts } = answer.deleted;
      const what = parts.length > 1 ? `all ${parts.length} copies of ${label.replace(/ [0-9]+$/, '')}` : label; // a pattern makes them in one line
      keepHistory(
        [
          ...page.history.undo,
          {
            renamed: true,
            edits,
            parts: {},
            labels: {},
            files: {},
            deleted: { part, label, what, file: files[0] ?? shows, shows, type },
          },
        ],
        [],
      );
      await sayDeleted(shows, `Deleted ${what}. ${keys('⌘Z')} brings it back`);
    })
    .catch(() => edgeRule.say(`${label} isn't deleted, the builder isn't running`));
}
// a part that is made becomes one that is only shown, or the other way round
export function referPart(part) {
  if (page.shown.report?.focus) return edgeRule.say('Show all parts first, then change it');
  const label = part.replaceAll(/[-_]/g, ' ').replace(/^./, c => c.toUpperCase());
  page.queue = page.queue
    .then(async () => {
      const problem = await saveAll();
      if (problem) return edgeRule.say(`${label} isn't changed: ${problem}`);
      const reply = await post('/reference', { part });
      if (!reply.ok)
        return edgeRule.say(
          `${label} isn't changed. ${reply.status === 409 ? await reply.text() : 'Restart letcad, then reload: the one running is older than this page'}`,
        );
      const { edits, isReference, place, notes } = (await reply.json()).changed;
      keepHistory([...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, refers: true }], []);
      await loadCode(page.codeVersion);
      const line = page.code.get(place.file)?.split('\n')[place.line - 1];
      if (line) showCode(place.file, line);
      const text = `${label} is now ${isReference ? 'only for reference' : 'a part you make'}. ${keys('⌘Z')} undoes it`;
      if (notes.length) edgeRule.say([text, ...notes].join('. '));
      else sayShortly(text);
    })
    .catch(() => edgeRule.say(`${label} isn't changed, the builder isn't running`));
}

export async function askToCopy(part, way) {
  const reply = await post('/copy', { part, way }).catch(() => undefined);
  if (reply?.ok) return reply.json();
  return {
    problem: !reply
      ? "The builder isn't running"
      : reply.status === 409
        ? await reply.text()
        : 'Restart letcad, then reload: the one running is older than this page',
  };
}
// gives what is wrong, or nothing
export async function copyPart(part, way) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = page.shown.report?.focus ? 'Show all parts first' : await saveAll())) return;
      const answer = await askToCopy(part, way);
      if ((problem = answer.problem)) return;
      const { edits, part: copy, place } = answer.made;
      const one = copy === part ? undefined : { part: copy, file: place.file }; // of a pattern none is selected, to see them all
      keepHistory(
        [...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, added: one, refers: true }],
        [],
      );
      await loadCode(page.codeVersion);
      const line = page.code.get(place.file)?.split('\n')[place.line - 1];
      if (line) showCode(place.file, line);
      page.added = one;
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}
export async function sayCopied(part, way) {
  const problem = await copyPart(part, way);
  if (problem) edgeRule.say(`${spoken(part)} isn't copied. ${problem}`);
}
export async function sayDeleted(shows, text) {
  page.added = undefined;
  select();
  await loadCode(page.codeVersion);
  showCode(shows, `Assembly {`);
  sayShortly(text);
}
export function sayShortly(text) {
  edgeRule.say(text);
  setTimeout(() => {
    if (edgeRule.said() === text) edgeRule.say('');
  }, 6000);
}

export async function keepMove(parts, by) {
  // the one that is on its way to the page has the moves before this
  const now = await fetch('/state')
    .then(r => r.json())
    .catch(() => undefined);
  if (now?.report && now.current !== false) return; // built already
  page.moves.push({ parts, by, since: now?.report?.id ?? page.shownId });
  placeMoved();
  arrange();
}
// gives what is wrong, or nothing
export async function movePart(part, parts, by) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = await saveAll())) return;
      const reply = await post('/move', { part, by });
      if (!reply.ok) {
        problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to move parts';
        return;
      }
      const { edits, place } = (await reply.json()).moved;
      keepHistory(
        [...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, moved: { parts, by } }],
        [],
      );
      await keepMove(parts, by);
      await loadCode(page.codeVersion);
      const line = page.code.get(place.file)?.split('\n')[place.line - 1];
      if (line) showCode(place.file, line.trim(), place.line - 1);
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}

// the model with the new names is about to be shown: what is hidden, alone, see-through or selected stays so
export function followNames() {
  for (const { parts, labels } of page.newNames) {
    for (const g of page.groups) g.label = labels[g.label] ?? g.label;
    if (page.isolated)
      page.isolated = page.isolated.part
        ? { part: parts[page.isolated.part] ?? page.isolated.part }
        : { layer: labels[page.isolated.layer] ?? page.isolated.layer };
    page.selected = parts[page.selected] ?? page.selected;
    page.menuPart = parts[page.menuPart] ?? page.menuPart;
    page.pickedFit = page.pickedFit
      ?.split(' / ')
      .map(n => parts[n] ?? n)
      .join(' / ');
  }
  page.newNames = [];
}
