// What a part's code does, step by step, in the order of the code: a list to read. Pointing at a step marks its code, a click goes
// there. The server reads the steps (Code2CADCore's CodeSteps), also from code that is typed and not saved yet.

const icons = {
  shape: '<path d="M8 1.8 13.6 5v6L8 14.2 2.4 11V5zM2.4 5 8 8.2 13.6 5M8 8.2v6"/>',
  round: '<path d="M2.5 13.5v-11h4a7 7 0 0 1 7 7v4z"/>',
  hollow: '<path d="M2 2v12h12V2h-3v9H5V2z"/>',
  cut: '<path d="M2 2h12v12H2z"/><circle cx="8" cy="8" r="3.2"/>',
  add: '<path d="M8 3v10M3 8h10"/>',
  move: '<path d="M8 14.5v-13M6 3.5l2-2 2 2M6 12.5l2 2 2-2M1.5 8h13M3.5 6l-2 2 2 2M12.5 6l2 2-2 2"/>',
  look: '<path d="M8 1.8c2.6 3 4.2 5.2 4.2 7.7a4.2 4.2 0 0 1-8.4 0C3.8 7 5.4 4.8 8 1.8z"/>',
  logic: '<path d="M4 2.5v11M4 6.5h4.5a3 3 0 0 0 3-3v-.5M9.5 4.5l2-2 2 2"/>',
  code: '<path d="M5.5 4.5 2 8l3.5 3.5M10.5 4.5 14 8l-3.5 3.5"/>',
};
const svg = (paths, name = '') => `<svg viewBox="0 0 16 16" class="${name}" aria-hidden="true">${paths}</svg>`;
const chevron = svg('<path d="M6 3.5 10.5 8 6 12.5"/>');
const element = (tag, props, ...children) => { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; };

// ctx: { box, source: the painted code, post, typed(): { file: text }, text(file), shown(): the file shown, look(file, line) }
export function stepping(ctx) {
  let parts = [], open, turn = 0;  // open: the part whose steps are shown
  let chosen, pointed, caretAt;  // paths of steps, such as "Bin/3/0"
  const folds = new Map();  // path: open or not, for those turned by hand
  const byPath = new Map();  // path: { step, row }

  async function refresh() {
    const mine = ++turn;
    const reply = await ctx.post('/steps', { typed: ctx.typed() }).catch(() => undefined);
    const now = reply?.ok ? await reply.json() : undefined;
    if (!now || mine !== turn || JSON.stringify(now) === JSON.stringify(parts)) return;
    parts = now;
    if (!parts.some(p => p.label === open)) open = parts[0]?.label;
    draw();
  }

  const isOpen = path => folds.get(path) ?? path.split('/').length === 2;  // at first what is right in the part's own steps

  function rowOf(step, path) {
    const name = element('b', { textContent: step.title });
    const row = element('button', { type: 'button', className: `step ${step.kind}`, title: `${step.file}, line ${step.line}` });
    row.innerHTML = svg(icons[step.kind] ?? icons.code);
    row.append(name, element('code', { textContent: step.detail }));
    row.onpointerenter = row.onfocus = () => { pointed = path; mark(); };
    row.onpointerleave = row.onblur = () => { if (pointed === path) { pointed = undefined; mark(); } };
    row.onclick = () => { chosen = path; ctx.look(step.file, step.line); mark(); };
    byPath.set(path, { step, row });
    const item = element('li', { className: step.starts ? 'starts' : '' });
    if (!step.steps.length) { item.append(row); return item; }
    const inner = listOf(step.steps, path), fold = element('button', { type: 'button', className: 'fold', innerHTML: chevron });
    const set = on => { inner.hidden = !on; fold.setAttribute('aria-expanded', on); fold.ariaLabel = fold.title = `${on ? 'Fold' : 'Unfold'} ${step.title}`; };
    fold.onclick = () => { folds.set(path, inner.hidden); set(inner.hidden); };
    set(isOpen(path));
    item.append(fold, row, inner);
    return item;
  }
  const listOf = (steps, path) => element('ol', {}, ...steps.map((s, i) => rowOf(s, `${path}/${i}`)));

  function draw() {
    byPath.clear();
    ctx.box.replaceChildren(...parts.map(part => {
      const section = element('section', {}), on = part.label === open;
      const head = element('button', { type: 'button', className: 'step-part', innerHTML: chevron, onclick: () => { open = on ? undefined : part.label; draw(); } }, part.label);
      head.setAttribute('aria-expanded', on);
      section.append(head);
      if (on) section.append(listOf(part.steps, part.label));
      return section;
    }), ...(parts.length ? [] : [element('p', { textContent: "No steps to show: they are read from a part's struct with a body" })]));
    mark();
  }

  // ---- in the code

  const marks = { step: globalThis.Highlight && new Highlight() };
  if (marks.step) CSS.highlights.set('step', marks.step);

  function mark() {
    for (const [path, { row }] of byPath) {
      row.setAttribute('aria-current', path === chosen);
      row.classList.toggle('at-caret', path === caretAt);
    }
    marks.step?.clear();
    const step = byPath.get(pointed ?? chosen)?.step, rows = [...ctx.source.querySelectorAll(':scope > div')];
    for (const row of rows) row.classList.remove('in-step');
    if (!step || step.file !== ctx.shown()) return;
    let start = 0;
    for (const [i, line] of (ctx.text(step.file) ?? '').split('\n').entries()) {
      const from = Math.max(step.from - start, line.search(/\S|$/)), to = Math.min(step.to - start, line.trimEnd().length);
      start += line.length + 1;
      if (from >= to || !rows[i]) continue;
      rows[i].classList.add('in-step');
      if (marks.step) marks.step.add(rangeIn(rows[i], from, to));
    }
  }

  function rangeIn(row, from, to) {
    const range = document.createRange(), texts = document.createTreeWalker(row, NodeFilter.SHOW_TEXT);
    let at = 0, node, begun = false;
    range.selectNodeContents(row);
    while ((node = texts.nextNode())) {
      const end = at + node.length;
      if (!begun && from < end) { range.setStart(node, from - at); begun = true; }
      if (to <= end) { range.setEnd(node, Math.max(0, to - at)); break; }
      at = end;
    }
    return range;
  }
  // the lines are drawn again after each change
  new MutationObserver(mark).observe(ctx.source, { childList: true });

  // the smallest step there, in the part that is open
  const smallest = fits => [...byPath].filter(([, { step }]) => fits(step)).sort(([, a], [, b]) => (a.step.to - a.step.from) - (b.step.to - b.step.from))[0]?.[0];

  // ---- typing, and the caret

  let typing;
  ctx.source.addEventListener('input', () => { clearTimeout(typing); chosen = pointed = undefined; mark(); typing = setTimeout(refresh, 150); });
  document.addEventListener('selectionchange', () => {
    const editor = document.activeElement;
    if (editor?.id !== 'editor') return;
    const at = editor.selectionStart, next = smallest(s => s.file === ctx.shown() && s.from <= at && at <= s.to);
    if (next !== caretAt) { caretAt = next; mark(); }
  });

  return {
    refresh,
    // a part clicked on the model, or none
    part(label) {
      if (label === undefined || label === open || !parts.some(p => p.label === label)) return;
      open = label;
      chosen = undefined;
      draw();
    },
    // the line that made the surface clicked on the model
    line(file, line) {
      const path = smallest(s => s.file === file && s.line === line) ?? smallest(s => s.file === file && s.line <= line && line < s.line + (ctx.text(file) ?? '').slice(s.from, s.to).split('\n').length);
      chosen = path;
      if (!path) return mark();
      const names = path.split('/');
      for (let n = 2; n < names.length; n++) folds.set(names.slice(0, n).join('/'), true);
      draw();
      byPath.get(path).row.scrollIntoView({ block: 'nearest' });
    },
  };
}
