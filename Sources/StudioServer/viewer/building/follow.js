// Asks the server what it is building, a few times a second, and shows what is new
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { problems, showsChecks, unlisted } from './checks.js';
import { drawCheck, drawFit } from './fit.js';
import { drawSteps, loading, offline, showMessages } from './progress.js';
import { showModel } from './show-model.js';
import { startCycle, timingReport, timingState } from './timing.js';
import { markError } from '../code/code-pane.js';
import { loadCode } from '../code/load-code.js';
import { sizesOfStep } from '../code/step-back.js';
import { setColors } from '../model/colours.js';
import { drawConstants } from '../model/constants.js';
import { drawRequirements } from '../model/requirements.js';
import { currentSizes, drawSizes, inputs, makeSizes, setSizes } from '../model/sizes.js';
import { findChanges } from '../instant-preview/changes.js';
import { askFlatSketch, hidePreview, preview, previewView } from '../instant-preview/show-preview.js';
import { asker, clicked, compared, sizeLabels, suggested, tester } from '../tools.js';
import { checkName, drawMenu } from '../view/part-menu.js';
import { arrange } from '../view/pieces.js';

export async function rebuild() {
  startCycle();
  sizesOfStep();
  if (!previewView.tree) loading('Building draft…');
  try {
    page.waiting = !(await post('/build', currentSizes())).ok;
  } catch {
    page.waiting = true;
    offline(true);
  }
  poll();
}

export let busy = false;

// while something is built the server says when it's done, so it is shown at once and not at the next poll
let following = false;
async function follow() {
  if (following) return;
  following = true;
  try {
    while (page.shown.building && !page.switching && !document.hidden) {
      // a browser keeps only a few requests open for all its tabs
      const { version } = page.shown;
      if (!(await fetch(`/changed?version=${version}&seconds=10`)).ok) break;
      while (busy) await new Promise(r => setTimeout(r, 20));
      await poll();
      if (page.shown.version === version) break; // nothing new, a later poll follows again
    }
  } catch {} // offline, which the next poll says
  following = false;
}
export async function poll() {
  if (busy || page.switching) return;
  busy = true;
  try {
    const state = await (await fetch('/state')).json();
    const { report, building, error } = state;
    timingState(building, error);
    if (state.focus && !page.isolated && !building) post('/focus', { parts: null }); // a reload loses the isolation
    offline(false);
    if (page.waiting) {
      page.waiting = false;
      setTimeout(rebuild);
    }
    page.codeBuilt = state.current !== false;
    page.shapeTools = state.tools ?? []; // one from before it said so writes the old names
    if (state.code !== page.codeVersion) {
      page.previewable = true;
      await loadCode(state.code);
      if (page.shown.report) preview(true); // here or in another editor: when only numbers changed, shown while the code compiles
    }
    if (previewView.tree && !page.typedShown && error && !building) {
      compared.clear();
      hidePreview();
      arrange();
    } // the build failed, the last good model is shown
    setColors(state.colors ?? []);
    markError(error);
    if (report) {
      const now = JSON.stringify(
        report.values.map(v => [v.key, v.group, v.label, v.min, v.max, v.standard, v.choices, v.names, v.whole]),
      ); // the JSON order varies
      if (now !== page.definitions && !page.holding) {
        const kept = page.edited && currentSizes();
        page.definitions = now;
        makeSizes(
          report.values.map(v => {
            if (!kept) return v;
            // the places of an enum's cases say nothing once it has others
            const same = String(v.names) === String(inputs.get(v.key)?.names),
              value = (same ? kept[v.key] : undefined) ?? v.standard;
            // a size that became an Int may still be held at a number with decimals
            return { ...v, value: v.whole ? Math.round(value) : value };
          }),
        );
      }
      const matches = report.values.every(v => Number(inputs.get(v.key).number.value) === v.value);
      if (matches) page.edited = false;
      // built from another window, or by `make build`
      else if (!page.edited && report.id !== page.lastSeen)
        setSizes(Object.fromEntries(report.values.map(v => [v.key, v.value])));
      page.lastSeen = report.id;
      if (report.id !== page.shownId) {
        timingReport(report, 'report');
        await showModel(state);
        timingReport(report, 'shown');
      }
    }
    drawSizes();
    if (page.taken && error && !building) suggested.hide();
    const waits = !previewView.tree && !page.moves.length && !suggested.showing(); // a part that was moved is there already
    // the model from the last time the project was open stays as clear as it was
    const reopened = report && state.base === '/preview/last/';
    loading(
      reopened
        ? ''
        : building === 'code' && waits
          ? 'Compiling your code…'
          : building === 'draft' && waits
            ? 'Building draft…'
            : !report && building
              ? 'Loading model…'
              : '',
    );
    if (state.steps) page.buildSteps = state.steps;
    drawSteps(
      building && !reopened && !suggested.showing() && ((building !== 'exact' && building !== 'check') || !report)
        ? state.steps
        : null,
    );
    const step = state.steps?.find(s => s.state === 'active');
    const moved = page.shown.building !== building || page.shown.report?.id !== report?.id;
    // another shape: the surface that was clicked may be elsewhere
    if (
      clicked.shown() &&
      JSON.stringify([page.shown.code, page.shown.report?.values.map(v => v.value)]) !==
        JSON.stringify([state.code, report?.values.map(v => v.value)])
    )
      clicked.clear();
    page.shown = state;
    if (moved) drawCheck();
    if (moved && building !== 'code') askFlatSketch();
    drawMenu();
    if (moved && !$('menu').hidden) checkName();
    tester.state(state);
    asker.state(state);
    findChanges();
    sizeLabels.update();
    const stale = report && report.values.some(v => Number(inputs.get(v.key).number.value) !== v.value);
    const status = $('status');
    status.className = building ? 'busy' : error || problems(report).length ? 'bad' : '';
    const now = step
      ? step.label.replace(/^./, c => c.toLowerCase()) +
        (step.total > 1 ? ` ${Math.min(step.done + 1, step.total)}/${step.total}` : '')
      : 'building';
    const before = previewView.tree ? 'Instant preview shown' : reopened ? 'Last model shown' : '';
    status.textContent =
      building === 'code'
        ? before
          ? `${before}, compiling your code…`
          : 'Compiling your code…'
        : building === 'draft'
          ? before
            ? `${before}, building draft…`
            : 'Building draft…'
          : building === 'check'
            ? `Exact check: ${now}…`
            : building
              ? `${before || 'Draft shown'}, exact model: ${now}…`
              : error
                ? 'Build failed, showing the last good model'
                : !report
                  ? 'No model yet'
                  : stale
                    ? 'These sizes are not built yet, press Rebuild'
                    : report.focus
                      ? `Built only ${report.focus.length === 1 ? report.focus[0].replaceAll('_', ' ') : `${report.focus.length} parts`}, no checks (${report.seconds.toFixed(1)} s)`
                      : report.draft
                        ? 'Draft, not checked'
                        : problems(report).length
                          ? 'Built, but checks failed'
                          : !showsChecks()
                            ? `Built (${report.seconds.toFixed(0)} s)`
                            : report.requirements?.some(r => r.status === 'unsure')
                              ? 'Quick checks done, a requirement is too close to tell'
                              : report.clearance?.quick
                                ? `Quick checks passed (${report.seconds.toFixed(0)} s)`
                                : `All checks passed (${report.seconds.toFixed(0)} s)`;
    showMessages([
      ...(page.notice ? [['bad', page.notice]] : []),
      ...(error ? [['bad', error]] : []),
      ...unlisted(report).map(p => ['bad', p]),
      ...(report?.notes ?? []).map(n => ['note', n]),
    ]);
  } catch {
    offline(true);
  }
  busy = false;
  follow();
}

$('show-checks').onchange = () => {
  localStorage.setItem('code2cad.checks', showsChecks() ? 'on' : 'off');
  drawFit();
  drawRequirements();
  drawConstants(page.shown.report?.constants ?? []);
  poll();
};
