// A part's name, typed over the one shown. The server says whether it can have another and changes the code
// ctx: { post, rename(part, to) }, which gives what is wrong, or nothing. The same box takes a new part's name, see type
export function renaming(ctx) {
  const box = Object.assign(document.createElement('form'), { id: 'rename-box', className: 'menu', hidden: true });
  const input = Object.assign(document.createElement('input'), {
    type: 'text',
    ariaLabel: 'New name',
    autocomplete: 'off',
    spellcheck: false,
    maxLength: 60,
  });
  const say = Object.assign(document.createElement('small'), { role: 'status' });
  box.append(input, say);
  document.querySelector('main').append(box);
  let save,
    busyText,
    busy = false,
    turn = 0;

  // whether it can be renamed: { name } as it is now, or { problem }
  async function check(name) {
    const reply = await ctx.post('/rename', { part: name }).catch(() => undefined);
    if (reply?.ok) return reply.json();
    return {
      problem: !reply
        ? "The builder isn't running"
        : reply.status === 409
          ? await reply.text()
          : 'Restart the viewer to rename parts',
    };
  }

  function place(at) {
    box.hidden = false;
    box.style.left = `${Math.max(8, Math.min(at.left - 15, innerWidth - box.offsetWidth - 8))}px`;
    box.style.top = `${Math.max(8, Math.min(at.top - 13, innerHeight - box.offsetHeight - 8))}px`;
  }

  // at: { left, top } on the page, of the name it is typed over
  async function open(name, at) {
    const mine = ++turn;
    const { name: now, problem } = await check(name);
    if (mine !== turn) return;
    if (problem) return tell(problem, at);
    type(now, at, to => ctx.rename(name, to), 'Renaming…');
  }

  // a name to type, from the one given. saves: gives what is wrong with it, or nothing
  function type(now, at, saves, meanwhile) {
    turn++;
    [save, busyText] = [saves, meanwhile];
    input.hidden = false;
    input.value = now;
    say.textContent = '';
    place(at);
    input.focus();
    input.select();
  }

  function tell(text, at) {
    turn++;
    input.hidden = true;
    say.textContent = text;
    place(at);
  }

  function close() {
    turn++;
    if (!busy) box.hidden = true;
  }

  box.onsubmit = async e => {
    e.preventDefault();
    if (busy || input.hidden) return;
    busy = input.readOnly = true;
    say.textContent = busyText;
    const problem = await save(input.value);
    busy = input.readOnly = false;
    say.textContent = problem ?? '';
    if (problem) input.focus();
    else close();
  };
  input.addEventListener('input', () => {
    say.textContent = '';
  });
  addEventListener(
    'keydown',
    e => {
      if (e.key !== 'Escape' || box.hidden) return;
      e.stopImmediatePropagation(); // it closes only this
      close();
    },
    true,
  );
  addEventListener(
    'pointerdown',
    e => {
      if (!box.contains(e.target)) close();
    },
    true,
  );
  return { open, type, tell, check, close };
}
