// The code beside the model: its tabs, its lines, and the line that is lit
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { editor, placeEditor, unsavedFiles } from './editor.js';
import { editNumber } from './number-field.js';
import { placeOf, showTrials } from './numbers.js';
import { colorCode, paintLine } from './paint-code.js';
import { revert } from '../editing/history.js';
import { markTreeFile, otherFiles } from '../model/files.js';
import { currentSizes } from '../model/sizes.js';

let unseen; // where to scroll to once the code is shown, as a hidden one can't be scrolled
export function drawCode(scroll) {
  if (page.editing) {
    page.drawLater = true;
    return;
  }
  if (!page.code.has(page.shownFile) && !otherFiles.has(page.shownFile)) page.shownFile = [...page.code.keys()][0];
  const tabs = [...page.code.keys()].map(name => [name, name.replace('.swift', '')]);
  for (const [key, other] of otherFiles)
    if (key === page.shownFile || other.inside) tabs.push([key, `${other.label} (${other.note ?? 'read-only'})`]);
  // the same buttons stay while the files do, so a click isn't lost to a redraw between press and release
  if (
    [...$('files').children].map(b => b.dataset.file + b.textContent).join('\n') !==
    tabs.map(t => t.join('')).join('\n')
  ) {
    $('files').replaceChildren(
      ...tabs.map(([name, label]) => {
        const button = Object.assign(document.createElement('button'), {
          textContent: label,
          onclick: () => (otherFiles.get(name)?.open ?? showCode)(name),
        });
        button.dataset.file = name;
        return button;
      }),
    );
  }
  for (const button of $('files').children) {
    const name = button.dataset.file,
      label = button.textContent;
    button.setAttribute('aria-pressed', name === page.shownFile);
    button.classList.toggle('unsaved', unsavedFiles.has(name));
    const git = page.gitLines.get(name);
    const changed = !!git && !!(git.added.length || git.changed.length || git.deleted.length);
    button.classList.toggle('uncommitted', changed);
    if (changed) button.setAttribute('aria-label', (button.title = `${label}, changed since the last commit`));
    else {
      button.removeAttribute('title');
      button.removeAttribute('aria-label');
    }
  }
  markTreeFile();
  const draft = unsavedFiles.get(page.shownFile);
  page.typingAt = document.activeElement === editor ? [editor.selectionStart, editor.selectionEnd] : null; // kept if the text is set again
  const lines = (draft?.text ?? page.code.get(page.shownFile) ?? otherFiles.get(page.shownFile)?.text ?? '')
    .trimEnd()
    .split('\n');
  let on = page.shownLine ? lines.findIndex(l => l.includes(page.shownLine)) : -1;
  if (on >= 0 && page.shownNear?.[0] === page.shownLine) {
    const off = i => Math.abs(i - page.shownNear[1]);
    lines.forEach((l, i) => {
      if (l.trim() === page.shownLine && (lines[on].trim() !== page.shownLine || off(i) < off(on))) on = i;
    });
  }
  const git = draft ? null : (page.gitLines.get(page.shownFile) ?? otherFiles.get(page.shownFile)?.git); // its lines are the saved file's
  const rows = lines.map((text, i) => {
    const row = document.createElement('div');
    row.innerHTML = paintLine(text, i);
    row.classList.toggle('on', i === on);
    if (i === on)
      row.querySelectorAll('var').forEach(v => {
        v.tabIndex = 0;
      });
    row.classList.toggle('wrong', page.errorLine?.[0] === page.shownFile && page.errorLine[1] === i + 1);
    const hunk = git?.hunks?.find(h => (h.count ? i >= h.at && i < h.at + h.count : i === Math.max(h.at - 1, 0)));
    if (hunk && page.code.has(page.shownFile)) {
      const lost = hunk.old.length,
        now = hunk.count;
      const all = changesAround(git.hunks, hunk);
      const undo = Object.assign(document.createElement('button'), {
        className: 'revert',
        onclick: e => revert(page.shownFile, e.altKey ? all : hunk),
      });
      undo.title = undo.ariaLabel = !lost
        ? `Remove ${now === 1 ? 'this added line' : `these ${now} added lines`} (${keys('⌘Z')} brings ${now === 1 ? 'it' : 'them'} back)`
        : !now
          ? `Bring back ${lost === 1 ? 'the deleted line' : `${lost} deleted lines`}`
          : lost > now
            ? `Revert this line to the last commit, with the ${lost - now === 1 ? 'line' : `${lost - now} lines`} deleted beside it (${keys('⌘Z')} undoes)`
            : `Revert ${now === 1 ? 'this line' : `these ${now} lines`} to the last commit (${keys('⌘Z')} undoes)`;
      if (all.count > now) undo.title += `. ${keys('⌥-click')} for all ${all.count} changed lines here`;
      row.prepend(undo);
    }
    if (git) {
      const n = i + 1;
      row.classList.toggle('git-added', git.added.includes(n));
      row.classList.toggle('git-changed', git.changed.includes(n));
      row.classList.toggle('git-deleted', git.deleted.includes(n) || (n === 1 && git.deleted.includes(0)));
    }
    return row;
  });
  for (const old of $('source').querySelectorAll(':scope > div')) old.remove(); // the textarea stays, with its focus and undo
  $('source').prepend(...rows);
  placeEditor();
  if (!draft) showTrials();
  else page.drawnTrials = JSON.stringify(currentSizes()); // the slider values aren't painted over typed text
  colorCode();
  if (scroll) scrollCode(scroll);
}

function scrollCode(to) {
  unseen = $('code').offsetWidth ? undefined : to;
  if (unseen) return;
  const target = $('source').querySelector(to);
  $('source').scrollTo({
    left: 0,
    top: target ? target.offsetTop - $('source').offsetTop - $('source').clientHeight / 3 : 0,
  });
}

// the code is shown again: at the line that was lit meanwhile, if any
export function codeShown() {
  if (unseen) scrollCode(unseen);
}

// the changed lines right above and below a changed line, with it, as one change
function changesAround(hunks, hunk) {
  let first = hunks.indexOf(hunk),
    last = first;
  const touch = (a, b) => a && b && a.at + a.count === b.at;
  while (touch(hunks[first - 1], hunks[first])) first--;
  while (touch(hunks[last], hunks[last + 1])) last++;
  const all = hunks.slice(first, last + 1);
  return { at: all[0].at, count: all.reduce((n, h) => n + h.count, 0), old: all.flatMap(h => h.old) };
}

// near: the number of the line, from 0, when it is known; then it is scrolled to again too
export function showCode(file, line, near) {
  if (file === page.shownFile && line === page.shownLine && near === undefined) return;
  page.shownNear = near === undefined ? undefined : [line, near];
  [page.shownFile, page.shownLine] = [file, line];
  drawCode('.on');
}

export function showSizeCode(key) {
  const place = placeOf(key);
  if (place) showCode(place.file, place.text);
}

$('source').addEventListener('click', e => {
  if (e.target.tagName === 'VAR' && page.code.has(page.shownFile)) editNumber(e.target);
});
$('source').addEventListener('keydown', e => {
  if (e.key !== 'Enter' || e.target.tagName !== 'VAR') return;
  e.preventDefault();
  editNumber(e.target);
});

export function markError(error) {
  const found = error?.match(/^(\w+\.swift), line (\d+):/);
  /** @type {[string, number] | undefined} */
  const next = found && [found[1], Number(found[2])];
  if (String(next ?? '') === String(page.errorLine ?? '')) return;
  page.errorLine = next;
  if (page.errorLine && page.code.has(page.errorLine[0])) page.shownFile = page.errorLine[0];
  drawCode(page.errorLine && '.wrong');
}
