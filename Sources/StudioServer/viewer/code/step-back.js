// A part as it was right after one of its steps, or without some of them: a click on a step in the list, or on its eye, shows it
// in place of the part, with a bar that says where that is and what is off. The code stays as it is, until "Keep in the code".
// The server makes the shapes, see StepBuilder.swift
import { page } from '../page.js';
import { $, inURL, post } from '../helpers.js';
import { loader } from '../building/show-model.js';
import { drawChanges } from '../instant-preview/changes.js';
import { hidePreview } from '../instant-preview/show-preview.js';
import { currentSizes } from '../model/sizes.js';
import {
  clicked,
  codeSteps,
  compared,
  edgeTools,
  holeTool,
  mover,
  pushPull,
  ruler,
  sketchTool,
  tester,
} from '../tools.js';
import { keepSteps } from '../editing/write-shape.js';
import { arrange, makePiece, removePiece } from '../view/pieces.js';

let place; // { owner, label, step, off } of the part that is stepped back or has other steps off than its code, while one is
let parts = []; // the steps of each part, as the list has them
let shapes = new Map(), // name: { geometry, lines }, what is shown of that part
  base; // the build they are of
let whole = new Map(); // name: the piece whose place it takes
let text = ''; // the code without its numbers, as it was
let turn = 0,
  asking = false,
  again = false;
let state = {}; // what the bar says: { busy, slow, flat, problem }
let expected; // { owner, step } to show once the code is read again, when a tool or undo changes it
let checks = false, // the whole part is to be built with what was written
  before = [], // what was wrong with it already
  broken; // and what is now

const bar = $('stepped');
const partOf = owner => parts.find(p => p.owner === owner);
// the steps that are commented out in the code, from 0
const offInCode = owner => (partOf(owner)?.steps ?? []).flatMap((s, i) => (s.off ? [i] : []));
// those the eyes changed
const turned = () => {
  const now = offInCode(place.owner);
  return { off: place.off.filter(i => !now.includes(i)), on: now.filter(i => !place.off.includes(i)) };
};
const isTurned = () => !!place && `${place.off}` !== `${offInCode(place.owner)}`;
const atEnd = () => place.step >= partOf(place.owner).steps.length - 1;
export const steppedBack = () => !!place;
// where the server finds that part, for what is asked of it; undefined for a part that is whole
export const steppedAt = name =>
  place && shapes.has(name) ? { owner: place.owner, step: place.step, off: place.off } : undefined;

// where a tool writes its call, for the server: after the step shown, undefined for a part that is whole
export const placeToWrite = owner => {
  const step = place?.owner === owner && partOf(owner)?.steps[place.step];
  return step ? { step: place.step, name: step.name } : undefined;
};
export const onlySketch = owner =>
  place?.owner === owner && state.flat
    ? 'There is only a sketch at this step, go on to the one that makes it a solid'
    : undefined;

// numbers, colours and switches in the code can change without its steps becoming others
const withoutNumbers = () =>
  JSON.stringify([...page.code]).replace(/#[0-9a-f]{6}\b|\b\d[\d_]*(\.\d+)?|\b(true|false)\b/gi, '0');

// a click on a step of a part, from 0. The last one is the part as it is
export function stepTo(owner, step) {
  const part = partOf(owner);
  if (!part?.back) return;
  show(owner, Math.min(step, part.steps.length - 1), place?.owner === owner ? place.off : offInCode(owner));
}

// a click on its eye: the part without that step, or with it again
export function turnStep(owner, step) {
  const part = partOf(owner);
  if (!part?.back) return;
  const here = place?.owner === owner,
    off = here ? place.off : offInCode(owner),
    now = off.includes(step) ? off.filter(i => i !== step) : [...off, step].sort((a, b) => a - b);
  show(owner, here ? place.step : part.steps.length - 1, now);
}

function show(owner, step, off) {
  const part = partOf(owner);
  if (step >= part.steps.length - 1 && `${off}` === `${offInCode(owner)}`) return backToNow();
  if (place?.owner !== owner) {
    putBack();
    forget();
    for (const tool of [mover, pushPull, sketchTool]) tool.stop();
    tester.cancel();
    compared.clear();
    hidePreview();
  }
  clicked.clear();
  place = { owner, label: part.label, step, off };
  if (isTurned()) for (const tool of [edgeTools, holeTool]) tool.stop();
  text = withoutNumbers();
  state = { flat: state.flat };
  draw();
  arrange();
  ask();
}

export function backToNow() {
  if (!place) return;
  place = undefined;
  putBack();
  forget();
  clicked.clear();
  draw();
  changed();
}

function forget() {
  turn++;
  for (const { geometry } of shapes.values()) geometry.dispose();
  [shapes, base] = [new Map(), undefined];
  state = {};
  [expected, checks, before, broken] = [undefined, false, [], undefined];
}

// ---- its shape

// the server makes one at a time: the latest sizes and step next
async function ask() {
  if (asking) {
    again = true;
    return;
  }
  asking = true;
  state.busy = true;
  draw();
  const late = setTimeout(() => {
    state.slow = true;
    draw();
  }, 1500);
  do {
    again = false;
    await load();
    if (checks && !again && place) await checkWhole();
  } while (again && place);
  clearTimeout(late);
  asking = false;
  state.busy = state.slow = false;
  draw();
}
export const sizesOfStep = () => place && ask();

// off: the steps it is made without, else those that are off in the code
const answerFor = async (owner, step, off) => {
  const reply = await post('/steps/at', { at: { owner, step, off }, values: currentSizes() }).catch(() => undefined);
  if (reply?.ok) return reply.json();
  return { error: reply ? await reply.text() : "The builder isn't running" };
};

async function load() {
  const { owner, step, off } = place,
    mine = turn,
    still = () => mine === turn && place?.owner === owner && place.step === step && place.off === off;
  const answer = await answerFor(owner, step, off);
  if (!still() || answer.error === 'stopped') return;
  if (answer.error) {
    Object.assign(state, { flat: false, problem: await firstWith([answer.error], still) });
    return;
  }
  if (answer.base !== base) {
    const loaded = await Promise.all(
      answer.parts.map(async p => [
        p.name,
        {
          geometry: await loader.loadAsync(answer.base + inURL(p.file)),
          lines: p.edges && (await fetch(answer.base + inURL(p.edges)).then(r => (r.ok ? r.json() : undefined))),
        },
      ]),
    ).catch(() => undefined);
    if (!still() || !loaded) return loaded?.forEach(([, s]) => s.geometry.dispose());
    putBack();
    for (const { geometry } of shapes.values()) geometry.dispose();
    [shapes, base] = [new Map(loaded), answer.base];
    takePlace();
    changed();
  }
  Object.assign(state, { flat: answer.flat, needed: answer.needed, problem: undefined });
  if (!answer.problems.length) return;
  draw();
  const problem = await firstWith(answer.problems, still);
  if (still()) state.problem = problem;
}

// what was written may be fine there, and break a step after it
async function checkWhole() {
  const { owner } = place,
    mine = turn,
    now = await wholeProblems(owner);
  if (mine !== turn || again || !now) return;
  checks = false;
  broken = now.find(p => !before.includes(p));
}
async function wholeProblems(owner) {
  const answer = await answerFor(owner, partOf(owner).steps.length - 1);
  return answer.error === 'stopped' ? undefined : answer.error ? [answer.error] : answer.problems;
}

// the step that broke the shape is the first one that says so
async function firstWith(problems, still) {
  const { owner, step, off } = place;
  let without = false; // it is only so without the steps that are off
  if (isTurned()) {
    const usual = await answerFor(owner, step);
    without = !(usual.error ? problems.includes(usual.error) : problems.some(p => usual.problems.includes(p)));
  }
  for (let i = 0; i < step && still(); i++) {
    const before = await answerFor(owner, i, off);
    if (before.error ? problems.includes(before.error) : problems.some(p => before.problems.includes(p)))
      return { step: i, text: problems[0], without };
  }
  return { step, text: problems[0], without };
}

function takePlace() {
  page.pieces = page.pieces.map(old => {
    const shape = shapes.get(old.name);
    if (!shape) return old;
    const part = { name: old.name, layer: old.group.label, color: old.json, explode: old.move };
    const piece = makePiece(part, shape.geometry, shape.lines, old.counters[0].renderOrder);
    piece.moved.copy(old.moved);
    piece.written.copy(old.written);
    piece.tint = old.tint;
    old.root.removeFromParent();
    old.face.removeFromParent();
    whole.set(old.name, { piece: old, scene: piece.root.parent });
    return piece;
  });
}
function putBack() {
  page.pieces = page.pieces.map(p => {
    const kept = whole.get(p.name);
    if (!kept) return p;
    removePiece(p);
    kept.piece.moved.copy(p.moved);
    kept.piece.written.copy(p.written);
    kept.piece.tint = p.tint;
    kept.scene.add(kept.piece.root, kept.piece.face);
    return kept.piece;
  });
  whole = new Map();
}
// other lines and surfaces are on screen
function changed() {
  edgeTools.model();
  holeTool.model();
  arrange();
  ruler.model();
  drawChanges();
}

// ---- what happens to the model meanwhile

// a model that was built takes the place of the one on screen: around removing the pieces of the old one
export const beforeModel = putBack;
export function afterModel() {
  if (!place) return ahead();
  if (!page.pieces.some(p => shapes.has(p.name)) && shapes.size) return backToNow(); // the part is gone
  if (place.leaving && page.codeBuilt) return backToNow(); // the model is what was kept
  takePlace();
  ask();
}

// a tool is about to write after the step shown
export async function beforeWriting(owner) {
  if (place?.owner === owner) before = (await wholeProblems(owner)) ?? [];
}
// It writes a step there, or undo takes it out or redo brings it back: that one is shown next, or the one before it. Said before
// the server is asked, as the new code may be here before its answer
export const expectNothing = () => {
  expected = undefined;
};
export function expectStep(owner, step, isBack = false) {
  if (place?.owner !== owner) return;
  expected = { owner, step: isBack ? (place.step >= step ? place.step - 1 : place.step) : step, checks: !isBack };
}
// the code was read again
export function codeOfStep() {
  if (!place || withoutNumbers() === text) return;
  if (expected?.owner !== place.owner || (isTurned() && !expected.kept)) return backToNow();
  clicked.clear();
  place.step = expected.step;
  place.leaving = expected.kept && atEnd(); // until the model is built without them
  text = withoutNumbers();
  [checks, broken, expected] = [expected.checks, undefined, undefined];
  state = { busy: state.busy, flat: state.flat };
}
// its steps, which come after that
export function stepsRead(now) {
  const same = !!place && !isTurned();
  parts = now;
  if (!place) return;
  if (!partOf(place.owner)?.back) return backToNow();
  if (same) place.off = offInCode(place.owner);
  ask(); // they may be others now
}

// compiled before the first click
export function ahead() {
  if (!place && codeSteps.opened() && partOf(codeSteps.opened())?.back)
    post('/steps/at', { values: currentSizes() }).catch(() => {});
}

// ---- the bar, and the list

const firstSentence = text => text.split(/\.\s+(?=[A-Z])/)[0]; // the advice after it is in the side panel, and its tooltip

function draw() {
  codeSteps.mark();
  document.querySelector('main').classList.toggle('stepped-back', !!place);
  bar.hidden = !place;
  const other = isTurned();
  for (const [tool, name] of [
    ['[data-draw]', 'Sketch'],
    ['[data-push]', 'Push and pull'],
    ['[data-move]', 'Move'],
    ['[data-bevel=chamfer]', 'Chamfer'],
    ['[data-bevel=fillet]', 'Round'],
    ['[data-bevel=hollow]', 'Hollow'],
    ['[data-hole]', 'Hole'],
  ]) {
    const button = document.querySelector(tool),
      isOff = !!place && (other || ['Sketch', 'Push and pull', 'Move'].includes(name));
    button.dataset.usual ??= button.dataset.tip;
    button.setAttribute('aria-disabled', String(isOff));
    button.dataset.tip = !isOff
      ? button.dataset.usual
      : other
        ? `${name} works on the part as its code makes it: show all steps or keep it in the code first`
        : `${name} works on the whole part: go back to now first`;
  }
  bar.classList.toggle('busy', !!place && !!state.busy);
  if (!place) return;
  const { steps } = partOf(place.owner),
    { problem } = state,
    several = page.groups.filter(g => g.printed).length > 1;
  bar.classList.toggle('turned', other);
  bar.classList.toggle('bad', !!problem || !!broken || !!state.unkept);
  const { off, on } = turned(),
    named = some => (some.length > 2 ? `${some.length} steps` : some.map(i => steps[i]?.title).join(' and ')),
    says = [
      atEnd() ? '' : `after ${steps[place.step]?.title}, step ${place.step + 1} of ${steps.length}`,
      [off.length && `without ${named(off)}`, on.length && `with ${named(on)}`].filter(Boolean).join(' and '),
    ].filter(Boolean),
    line = says.join(', ') || 'as it is in the code now';
  bar.querySelector('span').textContent = several ? `${place.label} ${line}` : line[0].toUpperCase() + line.slice(1);
  $('keep-off').hidden = $('all-steps').hidden = !other;
  $('all-steps').textContent = offInCode(place.owner).length ? 'As in the code' : 'Show all';
  $('to-now').hidden = atEnd() && other;
  const broke = problem && problem.step !== place.step ? `Step ${problem.step + 1}, ${steps[problem.step].title}` : '';
  bar.querySelector('small').title = problem?.text ?? broken ?? '';
  bar.querySelector('small').textContent = state.unkept
    ? `Not kept: ${state.unkept}`
    : problem
      ? problem.without
        ? `Without ${off.length > 1 ? 'them' : off.length ? 'it' : 'that change'}, step ${problem.step + 1}, ${steps[problem.step].title}, can't be made: ${firstSentence(problem.text)}`
        : `${broke ? `${broke}, broke it` : 'This step broke it'}: ${firstSentence(problem.text)}`
      : broken
        ? `With this step the part can't be made to its end: ${firstSentence(broken)}. ${keys('⌘Z')} takes it back`
        : state.slow
          ? 'compiling its steps, this takes longest the first time'
          : state.flat
            ? 'only a sketch yet, shown as a thin sheet'
            : state.needed
              ? 'it makes the solid, so it stays'
              : '';
}
// for the list: the steps after the one shown are dim, and which one broke the shape
export const stepMarks = owner =>
  place?.owner === owner
    ? { at: atEnd() ? Infinity : place.step, broke: state.problem?.step, off: place.off }
    : { at: Infinity, off: offInCode(owner) };

$('to-now').onclick = () => backToNow();
$('all-steps').onclick = () => show(place.owner, place.step, offInCode(place.owner));
$('keep-off').onclick = async () => {
  if (!isTurned()) return;
  const { owner, step, off } = place,
    problem = await keepSteps({ owner, off, names: partOf(owner).steps.map(s => s.name) }, () => {
      if (place?.owner === owner) expected = { owner, step, kept: true };
    });
  if (problem && place?.owner === owner) {
    state.unkept = problem;
    draw();
  }
};
// typing changes the code, which the shape shown wouldn't follow
$('source').addEventListener('input', e => {
  if (e.target.id === 'editor') backToNow();
});
// a tool for the whole part does nothing meanwhile, also by its key
$('shapes').addEventListener(
  'click',
  e => {
    if (e.target.closest('[aria-disabled=true]')) e.stopImmediatePropagation();
  },
  true,
);
