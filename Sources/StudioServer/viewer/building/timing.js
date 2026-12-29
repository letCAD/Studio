// Build timing, for who turns it on in the settings: from a change until the draft, then the exact model, is on screen
import { page } from '../page.js';
import { $ } from '../helpers.js';

const timingColors = {
  compile: '#8b5cf6',
  shapes: '#3b82f6',
  mesh: '#14b8a6',
  references: '#a8a29e',
  checks: '#f97316',
  requirements: '#ec4899',
  other: '#71717a',
  load: '#22c55e',
  live: '#eab308',
};
export function startCycle() {
  page.timed = { start: Date.now(), marks: {} };
  $('timing').hidden =
    !$('show-timing').checked || !!document.querySelector(':is(#bevel, #hole, #move, #repeat, #measure):not([hidden])'); // their bars are in the same place
  drawTiming();
}
export function timingState(building, error) {
  if ((!page.timed || page.timed.marks.done) && (building === 'code' || building === 'draft')) startCycle(); // changed in an editor
  if (!page.timed || page.timed.marks.done) return;
  page.timed.stage = building;
  if (building === 'code') page.timed.compiled = true;
  if (!building && error) ((page.timed.marks.done = Date.now()), (page.timed.failed = true));
  drawTiming();
}
export function timingReport(report, what) {
  if (!page.timed || page.timed.marks.done || !report.started || report.started * 1000 < page.timed.start - 1000)
    return; // not from this change
  const kind = report.draft ? 'draft' : 'exact';
  if (what === 'report') page.timed[kind] = report;
  else if (page.timed[kind]) {
    page.timed.marks[kind + 'Shown'] = Date.now();
    if (kind === 'exact') page.timed.marks.done = Date.now();
  }
  drawTiming();
}

function drawTiming() {
  if (!page.timed) return;
  const m = page.timed.marks,
    now = m.done ?? Date.now(),
    segments = [];
  let at = page.timed.start;
  const add = (key, label, ms, phase) => {
    segments.push({ key, label, ms: Math.max(ms, 0), phase });
    at += Math.max(ms, 0);
  };
  // a build as its builder timed it: waiting for it (compiling first, maybe), its steps, then the rest (launch, saving)
  const build = (phase, report) => {
    if (!report) {
      const label =
        page.timed.stage === 'code' ? 'Compiling Swift…' : `${phase === 'draft' ? 'Draft' : 'Exact'} building…`;
      return (add(page.timed.stage === 'code' ? 'compile' : 'live', label, now - at, phase), false);
    }
    const begin = report.started * 1000;
    if (begin - at > 50)
      add(
        phase === 'draft' && page.timed.compiled ? 'compile' : 'other',
        phase === 'draft' && page.timed.compiled ? 'Compiling Swift' : 'waiting for the builder',
        begin - at,
        phase,
      );
    let sum = 0;
    for (const [key, label] of [
      ['shapes', 'shapes'],
      ['mesh', 'meshing'],
      ['references', 'reference parts'],
      ['checks', 'clash checks'],
    ]) {
      const t = report.steps?.[key];
      if (t == null || t < 0.005) continue;
      segments.push({ key, label, ms: t * 1000, phase });
      sum += t * 1000;
    }
    const rest = report.seconds * 1000 - sum;
    if (rest >= 10) segments.push({ key: 'other', label: 'launch, saving', ms: rest, phase });
    at = begin + report.seconds * 1000;
    return true;
  };
  let going = page.timed.draft || !page.timed.exact ? build('draft', page.timed.draft) : true; // a quick draft can finish between two polls, unseen
  if (going && !page.timed.failed) going = build('exact', page.timed.exact);
  if (going && !page.timed.failed)
    add(
      m.exactShown ? 'load' : 'live',
      m.exactShown ? 'loading into the viewer' : 'Loading…',
      (m.exactShown ?? now) - at,
      'exact',
    );

  const total = segments.reduce((s, x) => s + x.ms, 0) || 1,
    seconds = ms => `${(ms / 1000).toFixed(ms < 10000 ? 2 : 1)} s`;
  $('timing').querySelector('header span').textContent = page.timed.failed
    ? 'failed'
    : m.done
      ? seconds(now - page.timed.start)
      : `${seconds(now - page.timed.start)}…`;
  $('timing')
    .querySelector('.bar')
    .replaceChildren(
      ...segments.map(s => {
        const i = document.createElement('i');
        i.className = `${s.phase} ${s.key}`;
        i.style.flexGrow = s.ms;
        i.style.background = timingColors[s.key];
        i.title = `${s.label}: ${seconds(s.ms)}`;
        return i;
      }),
    );
  const track = $('timing').querySelector('.track');
  track.querySelector('.mark')?.remove();
  if (m.draftShown) {
    const x = (m.draftShown - page.timed.start) / Math.max(now - page.timed.start, 1);
    const mark = Object.assign(document.createElement('div'), {
      className: `mark${x > 0.75 ? ' right' : x < 0.25 ? ' left' : ''}`,
    });
    mark.style.left = `${Math.min(x, 1) * 100}%`;
    mark.append(
      Object.assign(document.createElement('small'), {
        textContent: `draft on screen ${seconds(m.draftShown - page.timed.start)}`,
      }),
    );
    track.append(mark);
  }
  const rows = [];
  for (const phase of ['draft', 'exact']) {
    const mine = segments.filter(s => s.phase === phase);
    if (!mine.length) continue;
    const head = Object.assign(document.createElement('li'), { className: 'phase' });
    head.append(
      Object.assign(document.createElement('span'), { textContent: phase === 'draft' ? 'Draft' : 'Exact' }),
      Object.assign(document.createElement('small'), { textContent: seconds(mine.reduce((s, x) => s + x.ms, 0)) }),
    );
    rows.push(head);
    for (const s of mine) {
      const row = document.createElement('li');
      const dot = Object.assign(document.createElement('i'), { className: phase });
      dot.style.background = timingColors[s.key];
      row.append(
        dot,
        Object.assign(document.createElement('span'), { textContent: s.label }),
        Object.assign(document.createElement('b'), { textContent: seconds(s.ms) }),
        Object.assign(document.createElement('small'), { textContent: `${Math.round((s.ms / total) * 100)}%` }),
      );
      rows.push(row);
    }
  }
  $('timing')
    .querySelector('ol')
    .replaceChildren(...rows);
}
export function closeTiming() {
  $('timing').hidden = true;
}
$('show-timing').checked = localStorage.getItem('code2cad.timing') === 'on';
$('show-timing').onchange = () => {
  const on = $('show-timing').checked;
  localStorage.setItem('code2cad.timing', on ? 'on' : 'off');
  $('timing').hidden = !on || !page.timed;
};
$('timing').querySelector('header button').onclick = () => {
  $('show-timing').checked = false;
  $('show-timing').onchange();
};
