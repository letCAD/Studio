// The code of a part from letCAD's Parts library, such as HexNut's: read-only, in a tab beside the model's own files
import { page } from '../page.js';
import { drawCode, showCode } from './code-pane.js';
import { otherFiles } from '../model/files.js';
import { toggleCode } from '../view/panels.js';

let insideOf; // { part, code: a promise of { key, line, text, name }, or nothing for a part of the model's own code }
export function libraryCodeOf(part) {
  if (insideOf?.part !== part) {
    insideOf = {
      part,
      code: fetch('/inside?part=' + encodeURIComponent(part))
        .then(r => (r.ok ? r.json() : null))
        .catch(() => null)
        .then(found => found && { ...found, key: 'letCAD:' + found.file }),
    };
  }
  return insideOf.code;
}
export async function offerInside(part) {
  if (!part) insideOf = undefined; // asked again the next time, the code may have changed
  const found = part && (await libraryCodeOf(part));
  if (part !== page.selected) return;
  for (const [key, other] of otherFiles)
    if (other.inside && (found ? key !== found.key : part || key !== page.shownFile)) otherFiles.delete(key);
  if (found)
    otherFiles.set(found.key, {
      text: found.text,
      label: found.name,
      note: 'letCAD, read-only',
      inside: true,
      open: () => lookInside(found),
    });
  drawCode();
}
const lookInside = found => showCode(found.key, found.text.split('\n')[found.line].trim(), found.line);
// open: also when the code is hidden, for a button that asks for it
export async function showInside(part, open) {
  await offerInside(part);
  const found = await libraryCodeOf(part);
  if (!found || page.selected !== part) return;
  if (open) toggleCode(true);
  lookInside(found);
}

// a part's struct, in the model or in the library
export function showPart(name, group) {
  if (group.file) showCode(group.file, group.find);
  else showInside(name);
}
