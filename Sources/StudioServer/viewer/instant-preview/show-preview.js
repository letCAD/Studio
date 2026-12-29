// The instant preview on the page: the model drawn on the GPU from its LetCAD tree, while a slider moves or a number in the code changes, and until the draft is built
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { loading } from '../building/progress.js';
import { sizesOfStep, steppedBack } from '../code/step-back.js';
import { unsavedFiles } from '../code/editor.js';
import { currentSizes, inputs } from '../model/sizes.js';
import { PreviewView } from './preview.js';
import { compared, flatSketch } from '../tools.js';
import { arrange } from '../view/pieces.js';
import { lamp, plane, redraw, renderer, scene, sharp } from '../view/scene.js';
import { isShown } from '../view/selection.js';

export const previewView = new PreviewView(scene, renderer.capabilities.maxFragmentUniforms); // the instant preview
previewView.lamp = lamp;

export const builtAsShown = report =>
  page.codeBuilt && report.values.every(v => Number(inputs.get(v.key)?.number.value) === v.value);

async function askPreview() {
  const turn = ++page.previewTurn;
  const texts = Object.fromEntries([...unsavedFiles].map(([file, d]) => [file, d.text]));
  const number = page.trying?.();
  if (number) texts[number.file] = number.text;
  const response = await post('/sketch', { values: currentSizes(), drafts: texts });
  const tree = response.ok ? await response.json() : null;
  if (tree && !tree.none && !tree.error && turn > page.previewShown) {
    page.previewShown = turn;
    flatSketch.show(tree.sketches);
    if (tree.code === 'older')
      flatSketch.late(unsavedFiles.size ? 'Save the code to see its new rules' : 'Compiling your code…');
  }
  return tree;
}

export async function askFlatSketch() {
  if (!page.previewable || ++page.asksFlat > 1) return; // one at a time, the latest sizes next
  do {
    page.asksFlat = 1;
    await askPreview().catch(() => {
      /* the builder is away, the poll says so */
    });
  } while (page.asksFlat > 1);
  page.asksFlat = 0;
}

// typed: asked for by a change in the code, so an answer without it isn't shown: the change needs a compile, or isn't finished
export async function preview(typed = false) {
  if (!page.previewable) return;
  if (steppedBack()) sizesOfStep(); // built instead, which takes no longer
  if (steppedBack() || !$('instant').checked) return flatSketch.open ? askFlatSketch() : undefined;
  if (page.previewing) {
    page.previewAgain = true;
    page.previewAgainTyped &&= typed;
    return;
  } // one at a time, the latest sizes next
  page.previewing = true;
  const answer = askPreview();
  if (!previewView.tree && (!typed || page.trying?.())) compare();
  try {
    const tree = await answer;
    if (tree?.none) page.previewable = false;
    // shown even when the slider has moved on meanwhile, as it always has during a drag: it is newer than what is
    // on screen, and the next answer, for the latest sizes, follows straight after
    else if (tree && !tree.error && !(typed && tree.code === 'older')) {
      page.typedShown = tree.code === 'typed' && (unsavedFiles.size > 0 || !!page.trying?.());
      if (page.typedShown || tree.code === 'saved' || !(page.shown.report && builtAsShown(page.shown.report)))
        showPreview(tree);
      else if (previewView.tree) {
        compared.clear();
        hidePreview();
        arrange();
      } // back to how it was
    }
  } catch {
    /* the builder is away, the poll says so */
  }
  page.previewing = false;
  if (page.previewAgain) {
    const typed = page.previewAgainTyped;
    [page.previewAgain, page.previewAgainTyped] = [false, true];
    preview(typed);
  }
}

function compare() {
  const { report, building } = page.shown;
  if (!report || !page.codeBuilt || building === 'code' || building === 'draft' || !page.pieces.length) return;
  const values = Object.fromEntries(report.values.filter(v => v.value !== v.standard).map(v => [v.key, v.value]));
  compared.start(report, page.pieces, async () => (await post('/sketch', { values, drafts: {} })).json());
}

function showPreview(tree) {
  previewView.tree = tree;
  if (tree) compared.preview(tree);
  arrange();
  if (!previewView.tree) return;
  loading(); // the preview is what the loader was waiting to show
  const badge = $('instant-badge');
  badge.hidden = false;
  badge.querySelector('span').textContent = page.typedShown
    ? 'approximate, save the code for the exact model'
    : $('live').checked
      ? 'approximate, the exact model is on its way'
      : 'approximate, Rebuild makes the exact model';
  const notes = [...new Set(tree.issues ?? [])];
  const kept = (tree.parts ?? []).filter(p => p.opaque).map(p => p.name.replaceAll('_', ' '));
  if (kept.length) notes.push(`Shown from the last build: ${kept.join(', ')}`);
  badge.title = [
    'Drawn on the GPU from the LetCAD code, before OpenCascade builds it. Rounding a box or a cylinder, hollowing and cuts are close.',
    ...notes,
  ].join('\n');
  badge.querySelector('small').textContent = notes.length ? `${notes.length} not exact` : '';
}

// where the preview's parts are, their colours and which are shown, as the meshes have them
export function placePreview() {
  const names = previewView.show(
    previewView.tree,
    part => {
      const piece = page.pieces.find(p => p.name === part.name);
      const group = piece?.group ?? page.groups.find(g => g.label === (part.ghost ? 'Reference' : 'Parts'));
      return {
        color: piece?.tint ?? part.color ?? group?.color ?? (part.ghost ? 0xd9c65a : 0x5b8ec4),
        clear: group?.clear ?? 0,
        visible: piece ? isShown(piece) : !page.isolated,
        // drawn from the code, which has the moves written in it
        offset: piece ? piece.root.position.clone().sub(piece.written).toArray() : [0, 0, 0],
      };
    },
    $('axis').value ? plane : null,
  );
  page.previewed = new Set(names);
  if (!page.previewed.size) hidePreview();
  redraw();
}

// a high-resolution screen has four times the pixels to trace: while the preview can't keep up, it draws a quarter of them
let slowFrames = 0;
export function keepUp(time) {
  if (!previewView.tree || renderer.getPixelRatio() === 1) return;
  slowFrames = time > 30 && time < 500 ? slowFrames + 1 : 0; // longer is a shader being compiled, or a pause
  if (slowFrames < 3) return;
  renderer.setPixelRatio(1);
  redraw();
}

export function hidePreview() {
  previewView.hide();
  page.typedShown = false;
  slowFrames = 0;
  if (renderer.getPixelRatio() !== sharp) renderer.setPixelRatio(sharp);
  page.previewed = new Set();
  $('instant-badge').hidden = true;
  redraw();
}
