// What a part's code does, step by step, in the order of the code: a list to read, folded out under the part's row in the list of
// parts, one part at a time. Pointing at a step marks its code, a click goes there, and opens the 2D sketch of one that is flat. The server reads the steps (StudioCore's CodeSteps), also from code that is typed and not saved yet.

import { eyeIcon } from '../helpers.js';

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
const bin =
  '<path d="M2.5 4.2h11M6 4.2V2.8a.8.8 0 0 1 .8-.8h2.4a.8.8 0 0 1 .8.8v1.4M4 4.2l.6 8.7a1.1 1.1 0 0 0 1.1 1h4.6a1.1 1.1 0 0 0 1.1-1l.6-8.7M6.7 7v4M9.3 7v4"/>';
const svg = (paths, name = '') => `<svg viewBox="0 0 16 16" class="${name}" aria-hidden="true">${paths}</svg>`;
const chevron = svg('<path d="M6 3.5 10.5 8 6 12.5"/>');
const element = (tag, props, ...children) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children);
  return e;
};

// ctx: { rows(): [{ label, row }] of the parts, source: the painted code, post, steps(parts) tells what they are, opened(), step(owner, n) for a click on one of a part's own, eye(owner, n) for one on its eye, sketch(step, rules) for one that is flat, with where its `Outline { rules }` is, solid() for one that isn't, marks(owner): { at, broke, off }, typed(): { file: text }, text(file), shown(): the file shown, look(file, line) }
// remove(owner, n), move(owner, from, to) to try that, order(owner): of the rows while one is moved
export function stepping(ctx) {
  let parts = [],
    open,
    turn = 0; // open: the part whose steps are shown, at first none
  let list; // their element
  let chosen, pointed, caretAt; // paths of steps, such as "Bin/3/0"
  const folds = new Map(); // path: open or not, for those turned by hand
  const byPath = new Map(); // path: { step, row }

  async function refresh() {
    const mine = ++turn;
    const reply = await ctx.post('/steps', { typed: ctx.typed() }).catch(() => undefined);
    const now = reply?.ok ? await reply.json() : undefined;
    if (!now || mine !== turn || JSON.stringify(now) === JSON.stringify(parts)) return;
    parts = now;
    ctx.steps(parts);
    draw();
  }

  const every = (steps = parts.flatMap(p => p.steps)) => steps.flatMap(s => [s, ...every(s.steps)]);

  // the `Outline { rules }` that a step is, or that its name stands for
  function rulesOf(step) {
    const code = ctx.text(step.file) ?? '';
    if (step.name === 'Outline')
      return /^Outline\s*(\([^)]*\))?\s*\{/.test(code.slice(step.from, step.to))
        ? { file: step.file, first: step.line, last: step.line + code.slice(step.from, step.to).split('\n').length - 1 }
        : undefined;
    return step.starts && step.steps.length ? rulesOf(step.steps.at(-1)) : undefined;
  }

  function rowOf(step, path, n) {
    const name = element('b', { textContent: step.title });
    const row = element('button', {
      type: 'button',
      className: `step ${step.kind}`,
      title: `${step.sketch ? 'Open its 2D sketch: ' : ''}${step.file}, line ${step.line}`,
    });
    row.innerHTML = svg(icons[step.kind] ?? icons.code);
    row.append(name, element('code', { textContent: step.detail }));
    row.onpointerenter = row.onfocus = () => {
      pointed = path;
      mark();
    };
    row.onpointerleave = row.onblur = () => {
      if (pointed === path) {
        pointed = undefined;
        mark();
      }
    };
    row.onclick = () => {
      chosen = path;
      ctx.look(step.file, step.line);
      const part = parts.find(p => p.label === open);
      if (step.sketch) {
        ctx.sketch(step, rulesOf(step));
        return mark();
      }
      ctx.solid();
      if (part?.back && part.steps.includes(step) && !Object.keys(ctx.typed()).length)
        ctx.step(part.owner, part.steps.indexOf(step));
      mark();
    };
    const item = element('li', { className: step.starts ? 'starts' : '' }),
      eye = step.switches && element('button', { type: 'button', className: 'eye', innerHTML: eyeIcon }),
      remove = step.removes && element('button', { type: 'button', className: 'remove', innerHTML: svg(bin) }),
      buttons = [remove, eye].filter(Boolean),
      acts = buttons.length ? [element('span', { className: 'acts' }, ...buttons)] : [];
    item.style.setProperty('--acts', String(buttons.length));
    byPath.set(path, { step, row, eye });
    if (eye) {
      eye.setAttribute('aria-label', `Show the part with ${step.title}`);
      eye.onclick = () => {
        const part = parts.find(p => p.label === open);
        ctx.solid();
        if (part && !Object.keys(ctx.typed()).length) ctx.eye(part.owner, part.steps.indexOf(step));
      };
    }
    if (remove) {
      remove.title = `Remove ${step.title} from the code`;
      remove.setAttribute('aria-label', remove.title);
      remove.onclick = () => {
        ctx.solid();
        ctx.remove(parts.find(p => p.label === open).owner, n);
      };
    }
    if (step.moves) movable(item, row, step, n);
    if (!step.steps.length) {
      item.append(row, ...acts);
      return item;
    }
    const inner = listOf(step.steps, path),
      fold = element('button', { type: 'button', className: 'fold', innerHTML: chevron });
    const set = on => {
      inner.hidden = !on;
      fold.setAttribute('aria-expanded', on);
      fold.ariaLabel = fold.title = `${on ? 'Fold' : 'Unfold'} ${step.title}`;
    };
    fold.onclick = () => {
      folds.set(path, inner.hidden);
      set(inner.hidden);
    };
    set(folds.get(path) ?? false); // at first folded, for a short list that leaves the model in sight
    item.append(fold, row, ...acts, inner);
    return item;
  }
  const listOf = (steps, path, order = steps.map((_, i) => i)) =>
    element('ol', {}, ...order.map(i => rowOf(steps[i], `${path}/${i}`, i)));

  // A drag of its row, or ⌥ and an arrow, tries it in another place. n: its place in the code
  let refocus; // the row that had the focus, after they are drawn again
  function movable(item, row, step, n) {
    const [first, last] = step.moves,
      rows = () => [...item.parentElement.children],
      now = () => rows().indexOf(item),
      owner = () => parts.find(p => p.label === open)?.owner;
    const can = () => {
      const { moved } = ctx.marks(owner());
      return (moved === undefined || moved === n) && !Object.keys(ctx.typed()).length; // one at a time, of the saved code
    };
    const go = to => {
      ctx.solid();
      chosen = `${open}/${n}`;
      ctx.move(owner(), n, to);
    };
    row.setAttribute('aria-keyshortcuts', 'Alt+ArrowUp Alt+ArrowDown');
    row.addEventListener('keydown', e => {
      const by = { ArrowUp: -1, ArrowDown: 1 }[e.key],
        to = now() + by;
      if (!by || !e.altKey || !can()) return;
      e.preventDefault();
      e.stopPropagation();
      if (to < first || to > last) return;
      refocus = `${open}/${n}`;
      go(to);
    });
    row.addEventListener('pointerdown', down => {
      if (down.button || down.pointerType === 'touch' || !can()) return; // a finger scrolls the list
      drag(down, `${open}/${n}`, first, last, now(), go);
    });
  }

  // The list can be drawn again meanwhile, when a build is ready, so its rows are looked up at each move
  let drawn = () => {};
  function drag(down, path, first, last, from, go) {
    const page = document.documentElement,
      over = new AbortController(),
      item = () => byPath.get(path)?.row.parentElement;
    let to, y, scrolling;
    const mark = () => {
      const moved = item();
      if (to === undefined || !moved) return;
      const others = [...moved.parentElement.children].filter(r => r !== moved);
      const above = others.filter(r => {
        const { top, bottom } = r.getBoundingClientRect();
        return (top + bottom) / 2 < y;
      }).length;
      to = Math.min(last, Math.max(first, above));
      list.classList.add('dragging');
      moved.classList.add('dragged');
      for (const [i, r] of others.entries()) r.classList.toggle('drop', i === to - 1);
    };
    const scroll = () => {
      const { top, bottom } = list?.getBoundingClientRect() ?? {},
        by = y < top + 18 ? -6 : y > bottom - 18 ? 6 : 0;
      if (by) {
        list.scrollTop += by;
        mark();
      }
      scrolling = requestAnimationFrame(scroll);
    };
    const move = e => {
      y = e.clientY;
      if (to === undefined) {
        if (Math.abs(y - down.clientY) < 5) return;
        to = from;
        page.setPointerCapture(e.pointerId);
        scroll();
      }
      mark();
    };
    const end = e => {
      cancelAnimationFrame(scrolling);
      over.abort();
      drawn = () => {};
      if (to === undefined) return;
      list?.classList.remove('dragging');
      for (const r of list?.querySelectorAll('.dragged, .drop') ?? []) r.classList.remove('dragged', 'drop');
      // the click that comes with it isn't one on a step
      const still = new AbortController();
      addEventListener('click', c => c.stopImmediatePropagation(), { capture: true, signal: still.signal });
      setTimeout(() => still.abort());
      if (e.type === 'pointerup' && to !== from && item()) go(to);
    };
    drawn = mark;
    const heard = { capture: true, signal: over.signal };
    addEventListener('pointermove', move, heard);
    addEventListener('pointerup', end, heard);
    addEventListener('pointercancel', end, heard);
    addEventListener(
      'keydown',
      e => {
        if (e.key !== 'Escape' || to === undefined) return;
        e.stopImmediatePropagation();
        end(e);
      },
      heard,
    );
  }

  // an arrow in each part's row, and the steps after the open one's
  function draw() {
    const top = list?.dataset.part === open ? list?.scrollTop : 0;
    byPath.clear();
    list?.remove();
    list = undefined;
    for (const { label, row } of ctx.rows()) {
      const part = parts.find(p => p.label === label),
        on = !!part && label === open;
      let arrow = row.querySelector('.steps-fold');
      if (!arrow)
        row.prepend((arrow = element('button', { type: 'button', className: 'steps-fold', innerHTML: chevron })));
      arrow.disabled = !part; // its place stays, so the names are level
      arrow.setAttribute('aria-expanded', on);
      arrow.ariaLabel = arrow.title = `${on ? 'Hide' : 'Show'} the steps of ${label}`;
      arrow.onclick = () => {
        open = on ? undefined : label;
        chosen = pointed = undefined;
        draw();
        show();
        ctx.opened();
      };
      if (!on) continue;
      list = element('div', { className: 'steps' }, listOf(part.steps, label, ctx.order(part.owner)));
      list.dataset.part = label;
      row.after(list);
      list.scrollTop = top;
    }
    if (refocus) byPath.get(refocus)?.row.focus();
    refocus = undefined;
    mark();
    drawn();
  }
  const show = () => list?.scrollIntoView({ block: 'nearest' });

  // ---- in the code

  const marks = { step: globalThis.Highlight && new Highlight() };
  if (marks.step) CSS.highlights.set('step', marks.step);

  function mark() {
    const part = parts.find(p => p.label === open),
      { at, broke, off, moved } = part ? ctx.marks(part.owner) : { at: Infinity, off: [] };
    if (at < Infinity && !byPath.get(chosen)?.step.sketch && chosen?.split('/').length === open.split('/').length + 1)
      chosen = `${open}/${at}`; // a new step is shown
    for (const [path, { row, eye }] of byPath) {
      row.setAttribute('aria-current', path === chosen);
      row.classList.toggle('at-caret', path === caretAt);
      const n = Number(path.slice(open.length + 1).split('/')[0]); // of the part's own step it is in
      row.classList.toggle('later', n > at);
      row.classList.toggle('shown', n === at && !path.slice(open.length + 1).includes('/'));
      row.classList.toggle('broke', n === broke);
      row.classList.toggle('off', off.includes(n));
      row.classList.toggle('moved', n === moved && !path.slice(open.length + 1).includes('/'));
      if (!eye) continue;
      const on = !off.includes(n);
      eye.setAttribute('aria-pressed', on);
      eye.title = on ? 'Show the part without this step' : 'Show the part with this step';
    }
    marks.step?.clear();
    const step = byPath.get(pointed ?? chosen)?.step,
      rows = [...ctx.source.querySelectorAll(':scope > div')];
    for (const row of rows) row.classList.remove('in-step');
    if (!step || step.file !== ctx.shown()) return;
    let start = 0;
    for (const [i, line] of (ctx.text(step.file) ?? '').split('\n').entries()) {
      const from = Math.max(step.from - start, line.search(/\S|$/)),
        to = Math.min(step.to - start, line.trimEnd().length);
      start += line.length + 1;
      if (from >= to || !rows[i]) continue;
      rows[i].classList.add('in-step');
      if (marks.step) marks.step.add(rangeIn(rows[i], from, to));
    }
  }

  function rangeIn(row, from, to) {
    const range = document.createRange(),
      texts = document.createTreeWalker(row, NodeFilter.SHOW_TEXT);
    let at = 0,
      node,
      begun = false;
    range.selectNodeContents(row);
    while ((node = texts.nextNode())) {
      const end = at + node.length;
      if (!begun && from < end) {
        range.setStart(node, from - at);
        begun = true;
      }
      if (to <= end) {
        range.setEnd(node, Math.max(0, to - at));
        break;
      }
      at = end;
    }
    return range;
  }
  // the lines are drawn again after each change
  new MutationObserver(mark).observe(ctx.source, { childList: true });

  // the smallest step there, in the part that is open
  const smallest = fits =>
    [...byPath]
      .filter(([, { step }]) => fits(step))
      .sort(([, a], [, b]) => a.step.to - a.step.from - (b.step.to - b.step.from))[0]?.[0];

  // ---- typing, and the caret

  let typing;
  ctx.source.addEventListener('input', () => {
    clearTimeout(typing);
    chosen = pointed = undefined;
    mark();
    typing = setTimeout(refresh, 150);
  });
  document.addEventListener('selectionchange', () => {
    const editor = document.activeElement;
    if (editor?.id !== 'editor') return;
    const at = /** @type {any} */ (editor).selectionStart,
      next = smallest(s => s.file === ctx.shown() && s.from <= at && at <= s.to);
    if (next !== caretAt) {
      caretAt = next;
      mark();
    }
  });

  return {
    refresh,
    draw,
    mark,
    // the step whose sketch that is, as the code has it now
    sketched: place => every().find(s => s.sketch?.file === place.file && s.sketch.n === place.n),
    // the flat shapes drawn in the code of the model, each once, outlines first, with where their `Outline { rules }` is
    shapes() {
      const seen = new Set(),
        isNew = ({ file, n }) => !seen.has(`${file} ${n}`) && seen.add(`${file} ${n}`),
        found = every().filter(
          s => s.starts && s.sketch && /^(Outline|Rectangle|Circle|Slot|Arch)\b/.test(s.name) && isNew(s.sketch),
        ),
        isOutline = s => s.name.startsWith('Outline');
      return [...found.filter(isOutline), ...found.filter(s => !isOutline(s))].map(step => ({
        step,
        rules: rulesOf(step),
      }));
    },
    opened: () => parts.find(p => p.label === open)?.owner,
    // a part was selected: its steps take the place of another's, but don't open by themselves
    part(label) {
      if (!open || label === open || !parts.some(p => p.label === label)) return;
      open = label;
      chosen = undefined;
      draw();
    },
    // the line that made the surface clicked on the model, in this part
    line(file, line, label) {
      if (!parts.some(p => p.label === label)) return;
      if (open !== label) {
        open = label;
        draw();
      }
      const lines = s => ctx.text(file).slice(s.from, s.to).split('\n').length;
      chosen =
        smallest(s => s.file === file && s.line === line) ??
        smallest(s => s.file === file && s.line <= line && line < s.line + lines(s));
      const names = chosen?.split('/') ?? [];
      for (let n = 2; n < names.length; n++) folds.set(names.slice(0, n).join('/'), true);
      draw();
      show();
      byPath.get(chosen)?.row.scrollIntoView({ block: 'nearest' });
    },
  };
}
