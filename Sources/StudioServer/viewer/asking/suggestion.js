// Code a language model wrote: shown read-only beside the model's own, and one step of the undo history once it is taken
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { drawCode, showCode } from '../code/code-pane.js';
import { loadCode } from '../code/load-code.js';
import { keepHistory, saveAll } from '../editing/history.js';
import { otherFiles } from '../model/files.js';
import { hidePreview, previewView } from '../instant-preview/show-preview.js';
import { compared, suggested } from '../tools.js';
import { toggleCode } from '../view/panels.js';
import { isolate } from '../view/selection.js';

$('suggested').lastChild.onclick = () => suggested.hide();

function setTaken(on) {
  page.taken = on;
  $('suggested').firstChild.textContent = on ? 'In your code, building it…' : 'Suggested, not in your code yet';
  $('suggested').lastChild.hidden = on;
}
export function lookAtSuggested(preview) {
  setTaken(false);
  compared.clear();
  if (previewView.tree) hidePreview();
  return suggested.show(preview);
}

export function showProposed(file) {
  for (const key of [...otherFiles.keys()]) if (otherFiles.get(key).proposed) otherFiles.delete(key);
  if (file) {
    otherFiles.clear();
    otherFiles.set('ask:' + file.name, {
      text: file.text,
      label: file.name.replace('.swift', ''),
      note: { deleted: 'to delete', writing: 'being written' }[file.kind] ?? 'suggested',
      proposed: true,
      git: { added: file.added, changed: [], deleted: [] },
    });
    [page.shownFile, page.shownLine] = ['ask:' + file.name, undefined];
  } else if (!page.shownFile?.startsWith('ask:')) return;
  drawCode();
}

export function showWriting(file) {
  if (page.writing && !page.shownFile?.startsWith('ask:')) return;
  const box = $('source'),
    old = otherFiles.get(page.shownFile)?.text,
    end = page.writing !== file.name || box.scrollHeight - box.scrollTop - box.clientHeight < 40;
  if (page.writing === file.name && old === file.text) return;
  if (page.writing !== file.name) toggleCode(true);
  page.writing = file.name;
  showProposed({ ...file, kind: 'writing', added: [] });
  if (end) box.scrollTop = box.scrollHeight;
}
// gives what is wrong, or nothing
export async function useAnswer(id, edits, file) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = await saveAll())) return;
      if (page.isolated) isolate(); // else only that part would be built
      const reply = await post('/edits', { edits, parts: {}, back: false });
      if (!reply.ok) {
        problem = await reply.text();
        return;
      }
      keepHistory([...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, asked: id }], []);
      setTaken(true);
      showProposed();
      await loadCode(page.codeVersion);
      if (page.code.has(file)) showCode(file);
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}
