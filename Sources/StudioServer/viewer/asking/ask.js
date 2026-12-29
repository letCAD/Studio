// A part or a change described in words. The server asks the language model the person chose, with their own key, and checks
// that the code compiles; this shows what came back, and puts it in the model only when they say so
// ctx: { post, found(), ready() and use(id, edits, file), which give what is wrong or nothing, taken(id): whether that
// answer is in the model, show(file), hide(), write(file): the file under way,
// look(preview): the part in place of the model, away(), looking() }
const element = (tag, props = {}, ...children) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children);
  return e;
};

// what is written so far: the file under way, once it has its name, and the words around the code
export function writing(text) {
  const [before, ...blocks] = text.split(/^[ \t]*```/m),
    last = blocks.length - 1; // the odd ones are after a block's end
  const words = [before, ...blocks.filter((_, i) => i % 2)].join('').trim();
  const at = last - (last % 2),
    found = last >= 0 && blocks[at].match(/^\w*[ \t]+(?:[\w+-]+\/)*([\w+-]+\.swift)[ \t]*\n([^]*)$/);
  return { words, file: found ? { name: found[1], text: found[2] } : undefined };
}

export function asking(ctx) {
  const body = document.querySelector('#side-ask');
  let page; // what the server last said
  let shown; // the name of the suggested file in the code panel
  let seen; // the request whose answer was already opened
  let used; // { id, built } once the answer is in the model
  let says = ''; // what went wrong here
  let model = {}; // the viewer's state
  let sending = false;

  // ---- which model is asked

  const provider = element('select', { ariaLabel: 'Provider' });
  const name = element('input', { type: 'text', autocomplete: 'off', spellcheck: false, ariaLabel: 'Model' });
  const names = element('datalist', { id: 'ask-models' });
  name.setAttribute('list', names.id);
  const address = element('input', { type: 'text', autocomplete: 'off', spellcheck: false, ariaLabel: 'Address' });
  const key = element('input', { type: 'password', autocomplete: 'off', spellcheck: false, ariaLabel: 'API key' });
  key.setAttribute('data-1p-ignore', ''); // a password manager would offer to keep it
  const getKey = element('a', { target: '_blank', rel: 'noopener', textContent: 'Get a key' });
  const forget = element('button', { type: 'button', textContent: 'Remove key' });
  const save = element('button', { type: 'submit', className: 'primary', textContent: 'Save' });
  const setupSays = element('p', { className: 'bad', role: 'status' });
  const addressRow = element('label', {}, 'Address', address);
  const keptIn = element('span'),
    keep = element('small', {}, keptIn, getKey);
  const form = element(
    'form',
    {},
    element('label', {}, 'Provider', provider),
    addressRow,
    element('label', {}, 'Model', name, names),
    element('label', {}, 'API key', key),
    keep,
    setupSays,
    element('div', { className: 'buttons' }, forget, save),
  );
  const summary = element('summary');
  const setup = element('details', { className: 'setup' }, summary, form);

  const chosen = () => page.providers.find(p => p.id === provider.value);
  function fill() {
    const p = chosen();
    name.value = p.model;
    address.value = p.address;
    addressRow.hidden = p.id !== 'other';
    getKey.hidden = !p.keys;
    if (p.keys) getKey.href = p.keys;
    key.value = '';
    names.replaceChildren();
    drawKey();
  }
  function drawKey() {
    const saved = provider.value === page.provider && page.hasKey;
    key.placeholder = saved ? 'Saved' : provider.value === 'other' ? 'Only if it needs one' : 'Paste it here';
    forget.hidden = !saved;
  }
  provider.onchange = () => {
    setupSays.textContent = '';
    fill();
  };
  // what this key can use, once per visit to the settings
  name.onfocus = async () => {
    if (names.children.length || provider.value !== page.provider || (page.needsKey && !page.hasKey)) return;
    const reply = await fetch('/ask/models').catch(() => undefined);
    if (reply?.ok) names.replaceChildren(...(await reply.json()).map(value => element('option', { value })));
  };
  async function change(what) {
    save.disabled = forget.disabled = true;
    const reply = await ctx.post('/ask/settings', what).catch(() => undefined);
    save.disabled = forget.disabled = false;
    setupSays.textContent = reply?.ok ? '' : reply ? await reply.text() : "The builder isn't running";
    if (!reply?.ok) return false;
    key.value = '';
    await load();
    return true;
  }
  form.onsubmit = async e => {
    e.preventDefault();
    const what = {
      provider: provider.value,
      model: name.value,
      address: address.value,
      ...(key.value.trim() ? { key: key.value } : {}),
    };
    if (!(await change(what))) return;
    if (page.needsKey && !page.hasKey) {
      setupSays.textContent = 'Paste your key too';
      return;
    }
    setup.open = false;
    words.focus();
  };
  forget.onclick = () => change({ provider: provider.value, key: '' });

  // ---- the request and its answer

  const words = element('textarea', {
    rows: 4,
    ariaLabel: 'What to make or change',
    placeholder: 'A key cover for a 26 mm key, with a hole for a ring\nMake the walls thicker',
  });
  const send = element('button', { className: 'primary', textContent: 'Ask' });
  const thinking = element('select', {
    ariaLabel: 'How long it thinks',
    title: 'How long it thinks first. More helps with difficult parts, takes minutes and costs more',
  });
  thinking.append(
    ...[
      ['low', 'Quick'],
      ['medium', 'Careful'],
      ['high', 'Thorough'],
    ].map(([value, textContent]) => element('option', { value, textContent })),
  );
  thinking.onchange = () => change({ provider: page.provider, thinking: thinking.value });
  const goes = element('small');
  const asked = element('p', { className: 'asked' }),
    busy = element('p', { className: 'busy', role: 'status' }),
    written = element('pre', { ariaLabel: 'Written so far' });
  const text = element('p', { role: 'status' }),
    files = element('ul', { ariaLabel: 'Suggested files' }),
    wrong = element('ul', { ariaLabel: 'What is wrong' });
  const look = element('button', { className: 'primary', textContent: 'Preview' }),
    use = element('button', { className: 'primary', textContent: 'Use this code' }),
    fix = element('button', { textContent: 'Ask to fix it' });
  const stop = element('button', { textContent: 'Stop' }),
    clear = element('button', { textContent: 'Clear' });
  const count = element('small');
  body.append(
    words,
    element('div', { className: 'buttons' }, send, thinking),
    goes,
    asked,
    busy,
    written,
    text,
    files,
    wrong,
    element('div', { className: 'buttons' }, look, use, fix, stop, clear),
    count,
    setup,
  );

  // what the build found in code that was taken
  function found() {
    if (!used || model.building || !used.built) return [];
    return [
      ...(model.error ? [model.error] : []),
      ...(model.error ? [] : [...(model.report?.problems ?? []), ...(model.report?.notes ?? [])]),
    ];
  }
  const same = (e, key, make) => {
    if (e.dataset.key === key) return;
    e.dataset.key = key;
    e.replaceChildren(...make());
  }; // a click isn't lost to a redraw

  function draw() {
    if (!page) return;
    keptIn.textContent = `The key is kept ${page.keptIn}, never in the project. `;
    const p = page.providers.find(p => p.id === page.provider),
      working = !!page.step,
      ready = !page.needsKey || page.hasKey,
      answer = page.answer;
    summary.textContent = ready ? `${p.name}, ${p.model || 'no model chosen'}` : 'Choose a provider and add your key';
    goes.textContent = `Sends your words, this model’s Swift files and letCAD’s reference to ${page.host}${page.needsKey ? `, which charges it to your key` : ''}. You see the part before it’s in your code.`;
    send.disabled = !ready || working || sending;
    thinking.hidden = !page.thinking;
    thinking.disabled = working || sending;
    if (page.thinking && document.activeElement !== thinking) thinking.value = page.thinking;
    const said = working ? writing(page.written ?? '') : {},
      so = (said.file ? said.words : page.written) ?? ''; // the code itself is in the code panel
    if (said.file) ctx.write(said.file);
    written.hidden = !working || !so;
    if (written.textContent !== so) {
      const end = written.scrollHeight - written.scrollTop - written.clientHeight < 24; // someone who scrolled up is reading
      written.textContent = so;
      if (end) written.scrollTop = written.scrollHeight;
    }
    asked.hidden = !page.asked;
    asked.textContent = page.asked ?? '';
    busy.hidden = !working;
    busy.textContent = working ? `${page.step}… ${page.seconds} s` : '';
    const list = answer?.files ?? [],
      failed = !!answer?.problems.length,
      issues = found();
    const waiting = used && (model.building || !used.built);
    text.className = page.problem || says ? 'bad' : '';
    text.textContent =
      says ||
      page.problem ||
      [
        answer?.text,
        failed
          ? `It still doesn’t work after ${answer.tries} tries, so it can’t be used. Say it in another way, or ask for less at a time.`
          : '',
        used
          ? waiting
            ? 'In the model, building it…'
            : issues.length
              ? 'In the model, but the build says:'
              : keys('In the model, built and checked. ⌘Z takes it out again.')
          : list.length && !failed
            ? !page.preview
              ? 'It compiles. Look at the code, then use it.'
              : page.preview.state === 'building'
                ? 'It compiles. Building the part…'
                : page.preview.state === 'failed'
                  ? `The part can’t be shown: ${page.preview.problems[0]}`
                  : page.preview.problems.length
                    ? 'It builds, but:'
                    : 'It builds without problems. Use it, or ask for a change.'
            : '',
      ]
        .filter(Boolean)
        .join('\n\n');
    text.hidden = !text.textContent;
    same(files, used ? '' : JSON.stringify([page.id, shown, list.map(f => f.name)]), () =>
      used
        ? []
        : list.map(f => {
            const button = element(
              'button',
              { type: 'button', onclick: () => open(f) },
              element('span', { textContent: f.name }),
              element('small', { textContent: f.kind === 'changed' ? `+${f.added.length} −${f.removed}` : f.kind }),
            );
            button.setAttribute('aria-pressed', f.name === shown);
            return element('li', {}, button);
          }),
    );
    const lines = failed
      ? answer.problems
      : used
        ? issues
        : page.preview?.state === 'shown'
          ? page.preview.problems
          : [];
    same(wrong, JSON.stringify(lines), () => lines.map(l => element('li', { className: 'bad', textContent: l })));
    use.hidden = working || !!used || !answer?.edits.length;
    look.hidden = use.hidden || page.preview?.state !== 'shown';
    look.textContent = ctx.looking() ? 'Show mine' : 'Preview';
    look.classList.toggle('primary', !ctx.looking());
    use.classList.toggle('primary', look.hidden || ctx.looking());
    fix.hidden = working || !issues.length;
    stop.hidden = !working;
    clear.hidden = working || !page.asked;
    count.textContent = answer?.tokensIn
      ? `${answer.tokensIn.toLocaleString('en')} tokens sent, ${answer.tokensOut.toLocaleString('en')} received${answer.tries > 1 ? `, in ${answer.tries} tries` : ''}`
      : '';
    count.hidden = working || !count.textContent;
  }
  function open(file) {
    shown = file.name;
    ctx.show(file);
    draw();
  }

  let turn = 0,
    wanted = false; // the part, once it's built
  look.onclick = () => {
    if (ctx.looking()) return ctx.away();
    wanted = true;
    load();
  };
  async function load() {
    const mine = ++turn;
    const reply = await fetch('/ask').catch(() => undefined);
    if (!reply?.ok || mine !== turn) return; // an older viewer
    const first = !page,
      before = page?.provider,
      working = !!page?.step;
    page = await reply.json();
    if (mine !== turn) return;
    if (first) {
      provider.replaceChildren(...page.providers.map(p => element('option', { value: p.id, textContent: p.name })));
      setup.open = page.needsKey && !page.hasKey;
      ctx.found();
    }
    if (first || before !== page.provider) {
      provider.value = page.provider;
      fill();
    }
    drawKey();
    if (page.answer && seen !== page.id) {
      seen = page.id;
      wanted = !first; // it's shown by itself
      if (ctx.taken(page.id)) used = { id: page.id, built: true };
      else if (!first && page.answer.files.length)
        open(page.answer.files.find(f => f.kind === 'new') ?? page.answer.files[0]); // after a reload it waits for a click
    }
    if (working && !page.step && !page.answer?.files.length) ctx.hide(); // nothing came of what was being written
    if (working && page.problem && !words.value) words.value = page.asked; // to send it again
    if (wanted && page.preview?.state === 'shown') {
      wanted = false;
      if (!used)
        ctx.look(page.preview).catch(() => {
          says = "The part couldn't be loaded";
          draw();
        });
    }
    draw();
    if (page.preview?.state === 'building') setTimeout(load, 250);
    if (page.step) setTimeout(load, page.written ? 250 : 700);
  }

  async function request(prompt) {
    if (sending || !page || page.step) return;
    sending = true;
    says = '';
    draw();
    says = (await ctx.ready()) ?? '';
    if (!says) {
      const reply = await ctx.post('/ask', { prompt }).catch(() => undefined);
      says = reply?.ok ? '' : reply ? await reply.text() : "The builder isn't running";
      if (!says) {
        used = shown = undefined;
        wanted = false;
        ctx.hide();
        words.value = '';
      }
    }
    sending = false;
    await load();
  }
  send.onclick = () => {
    if (words.value.trim()) request(words.value.trim());
    else words.focus();
  };
  words.addEventListener('keydown', e => {
    if (e.key !== 'Enter' || !(e.metaKey || e.ctrlKey)) return;
    e.preventDefault();
    if (!send.disabled) send.onclick();
  });
  fix.onclick = () =>
    request(
      `The build says:\n${found()
        .map(l => `- ${l}`)
        .join('\n')}\n\nPut it right.`,
    );
  stop.onclick = async () => {
    await ctx.post('/ask/stop', {}).catch(() => {});
    load();
  };
  clear.onclick = async () => {
    await ctx.post('/ask/clear', {}).catch(() => {});
    used = shown = undefined;
    says = '';
    ctx.hide();
    load();
  };
  use.onclick = async () => {
    const { id, answer } = page;
    use.disabled = true;
    says = (await ctx.use(id, answer.edits, (answer.files.find(f => f.kind !== 'deleted') ?? {}).name)) ?? '';
    use.disabled = false;
    if (!says) {
      used = { id, built: false, from: model.report?.id };
      shown = undefined;
    }
    draw();
  };

  load();
  return {
    looked: () => draw(),
    busy() {
      wanted = false;
    }, // someone changes their own model meanwhile
    state(state) {
      model = state;
      // a build of the new code: another report than before, or an error, once nothing is under way
      if (
        used &&
        !used.built &&
        !state.building &&
        state.current !== false &&
        (state.error || (state.report && state.report.id !== used.from && !state.report.draft))
      )
        used.built = true;
      if (used && !used.built && !state.building && state.error) used.built = true;
      if (used) draw();
    },
    // ⌘Z took it out, or ⇧⌘Z put it back
    moved(id, on) {
      if (id !== page?.id) return;
      used = on ? { id, built: false, from: model.report?.id } : undefined;
      draw();
    },
    // another project was opened: its server has no request yet
    reset() {
      page = shown = seen = used = undefined;
      says = '';
      load();
    },
  };
}
