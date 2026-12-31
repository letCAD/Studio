// Opening another model, without leaving the page
import * as THREE from 'three';
import { nothingWorkedOut, page } from '../page.js';
import { $, post } from '../helpers.js';
import { drawFit } from '../building/fit.js';
import { busy, poll } from '../building/follow.js';
import { drawSteps, loading, showMessages } from '../building/progress.js';
import { closeTiming } from '../building/timing.js';
import { editor, saveFile, unsavedFiles } from '../code/editor.js';
import { unsaved } from '../code/numbers.js';
import { backToNow } from '../code/step-back.js';
import { keepHistory } from '../editing/history.js';
import { newFiles } from '../editing/parts.js';
import { drawConstants } from './constants.js';
import { drawFolders, openFile, otherFiles } from './files.js';
import { drawRequirements } from './requirements.js';
import { filterSizes, inputs, openAdvanced, writeTimer } from './sizes.js';
import { drawChanges, foundChanges } from '../instant-preview/changes.js';
import { hidePreview } from '../instant-preview/show-preview.js';
import {
  asker,
  clicked,
  compared,
  edgeRule,
  edgeTools,
  exploder,
  flatSketch,
  holeTool,
  mover,
  pushPull,
  renamer,
  ruler,
  sizeLabels,
  sketchTool,
  tester,
} from '../tools.js';
import { openTool } from '../view/cut.js';
import { fadeRow } from '../view/layers.js';
import { removePiece } from '../view/pieces.js';
import { drawIsolation, isShown } from '../view/selection.js';

export async function switchTo(folder, file) {
  if (page.switching || folder.path === page.modelFolder) return;
  if (unsaved().length && !confirm('Sizes not saved to code will be lost. Open another model?')) return;
  page.switching = true;
  page.notice = '';
  clearTimeout(writeTimer);
  freeze(true);
  loading(`Opening ${folder.name}…`);
  drawSteps();
  $('status').className = 'busy';
  $('status').textContent = `Opening ${folder.name}…`;
  await page.queue;
  for (const name of [...unsavedFiles.keys()]) if (!(await saveFile(name))) return stayOnPage(); // its message says why
  while (busy) await new Promise(r => setTimeout(r, 50)); // a poll under way would draw the old model again
  loading(`Opening ${folder.name}…`);
  const reply = await post('/open', { path: folder.path }).catch(() => undefined);
  if (!reply?.ok) {
    page.notice = `Can't open ${folder.name}${!reply ? ", the builder isn't running" : reply.status === 400 ? '' : `: ${await reply.text()}`}`;
    return stayOnPage();
  }
  const { name = folder.name, same } = await reply.json(); // a folder above models opens one of them
  if (same) {
    stayOnPage();
    return drawFolders();
  } // the model shown, in a tree that starts at the folder
  showMessages([
    ['note', 'The first time a project is opened takes some seconds, or a few minutes after an update of Studio.'],
  ]);
  const error = await waitForModel(page.modelFolder);
  if (error) {
    // it doesn't compile: the start page has the port, so it is asked for the model that was open
    page.notice = `Can't open ${folder.name}: ${error}`;
    showMessages([['bad', page.notice]]);
    loading('Going back to the open model…');
    if (
      !(await post('/launch/open', { path: page.modelFolder, top: page.topPath }).catch(() => undefined))?.ok ||
      (await waitForModel())
    )
      return location.reload();
    if (page.isolated) post('/focus', { parts: page.pieces.filter(isShown).map(p => p.name) });
    return stayOnPage();
  }
  forgetModel();
  $('title').textContent = name;
  stayOnPage();
  await drawFolders();
  if (file) openFile(file);
}
// the Open menu: the Mac's folder picker, asked by the server, and the projects opened before
export function showOpenMenu(on) {
  $('open-menu').hidden = !on;
  $('open').setAttribute('aria-expanded', on);
}
$('open').onclick = async () => {
  if (!$('open-menu').hidden) return showOpenMenu(false);
  const at = $('open').getBoundingClientRect(),
    menu = $('open-menu');
  $('open-recent').replaceChildren();
  showOpenMenu(true);
  menu.style.left = `${Math.max(8, Math.min(at.left, innerWidth - menu.offsetWidth - 8))}px`;
  menu.style.top = `${at.bottom + 4}px`;
  $('open-folder').focus();
  const reply = await fetch('/recent').catch(() => undefined);
  const recent = reply?.ok ? await reply.json() : [];
  if (!recent.length) return;
  $('open-recent').replaceChildren(
    Object.assign(document.createElement('strong'), { textContent: 'Recent' }),
    ...recent.map(p => {
      const button = Object.assign(document.createElement('button'), {
        title: p.path,
        onclick: () => {
          showOpenMenu(false);
          switchTo(p);
        },
      });
      button.setAttribute('role', 'menuitem');
      // the path is cut at its start when it's long, its end tells projects apart; the marks keep its slashes in place
      button.append(
        thumbnail(p.path),
        Object.assign(document.createElement('span'), { textContent: p.name }),
        Object.assign(document.createElement('span'), {
          textContent: `\u200e${p.path.slice(0, p.path.lastIndexOf('/')) || '/'}\u200e`,
          className: 'where',
        }),
      );
      return button;
    }),
  );
};
for (const key of document.querySelectorAll('kbd')) key.textContent = keys(key.textContent);
if (!isMac) {
  $('reveal').querySelector('span').textContent = 'Show in the file manager';
  $('open-folder').setAttribute('aria-keyshortcuts', 'Control+O');
}
// a new project or an example is chosen on the start page, which takes the viewer's place
$('open-start').onclick = async () => {
  showOpenMenu(false);
  if (page.switching || (unsaved().length && !confirm('Sizes not saved to code will be lost. Leave this model?')))
    return;
  page.switching = true;
  page.notice = '';
  clearTimeout(writeTimer);
  freeze(true);
  await page.queue;
  for (const name of [...unsavedFiles.keys()]) if (!(await saveFile(name))) return stayOnPage();
  if (!(await post('/open/start', {}).catch(() => undefined))?.ok) {
    page.notice = 'Restart the viewer to go to the start page';
    return stayOnPage();
  }
  while (!(await fetch('/launch').catch(() => undefined))?.ok) await new Promise(r => setTimeout(r, 200));
  location.reload();
};
let askingFolder = false;
export async function chooseFolder() {
  showOpenMenu(false);
  if ($('open').hidden || page.switching || askingFolder) return;
  askingFolder = true;
  const reply = await post('/open/choose', {}).catch(() => undefined);
  askingFolder = false;
  if (!reply?.ok) {
    page.notice = !reply ? "Can't open a folder, the builder isn't running" : 'Restart the viewer to open a folder';
    return poll();
  }
  const { path, problem } = await reply.json();
  if (problem) {
    page.notice = problem;
    return poll();
  }
  if (path) switchTo({ path: path.replace(/(.)\/$/, '$1'), name: path.split('/').filter(Boolean).pop() ?? '/' });
}
$('open-folder').onclick = chooseFolder;
// on a website there is only this model
fetch('/recent').then(
  reply => ($('open').hidden = reply.status === 404),
  () => {},
);

// the page follows the viewer on its port again, showing the same model or a new one
function stayOnPage() {
  page.switching = false;
  freeze(false);
  poll();
}
function freeze(on) {
  for (const part of [
    $('side-sizes'),
    $('side-checks'),
    $('side-tests'),
    document.querySelector('aside footer'),
    $('code'),
  ])
    part.inert = on;
}
// waits for the start page to become a viewer, of another model than `from`; gives the error if the model doesn't compile
async function waitForModel(from) {
  let answered = Date.now();
  while (true) {
    await new Promise(r => setTimeout(r, 300));
    const viewer = await fetch('/folders').catch(() => undefined); // the start page has none
    const { current } = viewer?.ok ? await viewer.json().catch(() => ({})) : {};
    if (current && current !== from) break;
    const start = viewer && !viewer.ok ? await fetch('/launch').catch(() => undefined) : undefined;
    const { error } = start?.ok ? await start.json().catch(() => ({})) : {};
    if (error) return error;
    if (viewer) answered = Date.now();
    $('offline').hidden = Date.now() - answered < 15000; // nobody has the port for a moment when it changes hands
  }
  $('offline').hidden = true;
}
// everything about the model that was open, as on a fresh page; the layout, the tree and the page's own settings stay
function forgetModel() {
  $('menu').hidden = $('file-menu').hidden = $('add-menu').hidden = true;
  renamer.close();
  page.newNames = [];
  page.added = undefined;
  backToNow();
  edgeTools.stop();
  holeTool.stop();
  sketchTool.stop();
  pushPull.stop();
  mover.stop();
  ruler.stop();
  page.moves = [];
  newFiles.clear();
  edgeRule.clear();
  edgeRule.say('');
  compared.clear();
  hidePreview();
  [page.previewable, page.previewAgain] = [true, false];
  flatSketch.clear();
  page.previewShown = page.previewTurn; // an answer on its way is the old model's
  page.pieces.forEach(removePiece);
  page.pieces = [];
  page.fitShapes.forEach(g => g.dispose());
  page.fitShapes = new Map();
  page.fit = page.fitList = page.pickedFit = page.pickedRequirement = undefined;
  page.requirements = [];
  page.workedOut = nothingWorkedOut();
  page.templatesChosen.clear();
  page.codeColors = [];
  tester.reset();
  page.choosing = page.isolated = page.selected = page.pointedSize = page.changesFor = page.findingChanges = undefined;
  foundChanges.clear();
  page.pointing = page.allSizes = false;
  page.groups = [];
  page.drawnLayers = page.unfolded = undefined;
  $('layers').replaceChildren(fadeRow);
  $('opacity').value = 1;
  exploder.reset();
  $('cut').value = 0.5;
  $('axis').querySelector('[data-axis=x]').click();
  for (const name of ['explode', 'cut']) openTool(name, false);
  page.flipped = false;
  page.homeView = new THREE.Vector3(1, -1.3, 0.8);
  inputs.clear();
  openAdvanced.clear();
  $('sizes').replaceChildren();
  drawConstants([]);
  clicked.clear();
  sizeLabels.clear();
  page.definitions = page.lastSeen = page.shownId = undefined;
  page.edited = page.waiting = page.holding = false;
  page.shown = {};
  page.code = new Map();
  page.gitLines = new Map();
  unsavedFiles.clear();
  otherFiles.clear();
  asker.reset();
  page.codeVersion = page.shownFile = page.shownLine = page.errorLine = page.typingAt = undefined;
  page.editing = page.drawLater = page.hasTyped = page.saveFailed = false;
  delete editor.dataset.file;
  page.notice = '';
  keepHistory([], []); // undo belongs to the model's files
  page.timed = undefined;
  page.buildSteps = [];
  closeTiming();
  showMessages([]);
  drawIsolation();
  filterSizes();
  drawFit();
  drawRequirements();
  drawChanges();
  editor.remove();
  $('files').replaceChildren();
  $('source').replaceChildren();
}
