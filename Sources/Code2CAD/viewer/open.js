const $ = id => document.getElementById(id);
const post = (path, value) => fetch(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(value) });

function problem(text) {
  $('problem').hidden = !text;
  $('problem').textContent = text ?? '';
}

function busy(name) {
  $('opening').hidden = !name;
  $('opening').querySelector('b').textContent = name ? `Compiling ${name}…` : '';
  for (const b of document.querySelectorAll('#start button, #path')) b.disabled = !!name;
}

async function open(path) {
  if (!path) return;
  problem();
  const reply = await post('/launch/open', { path });
  if (!reply.ok) return problem(await reply.text());
  const answer = await reply.json();
  if (answer.choose) return draw(await (await fetch('/launch')).json());
  busy(answer.name);
  follow();
}

// the start page turns into the viewer on the same port once the project is compiled
async function follow() {
  while (true) {
    await new Promise(r => setTimeout(r, 500));
    const reply = await fetch('/launch').catch(() => undefined);
    if (reply?.ok) {
      const state = await reply.json();
      if (state.error) { busy(); problem(state.error); return draw(state); }
      continue;
    }
    if ((await fetch('/state').catch(() => undefined))?.ok) return location.reload();
  }
}

function draw(state) {
  $('models').hidden = !state.top;
  if (state.top) {
    $('models').querySelector('h2').textContent = `Models in ${state.top.name}`;
    $('models').querySelector('.tree')?.remove();
    $('models').append(folderTree(state.top, { current: '', folder: f => open(f.path), file: path => open(path) }));
  }
  $('recent').hidden = !state.recent.length;
  $('recent').querySelector('ul').replaceChildren(...state.recent.map(p => {
    const button = Object.assign(document.createElement('button'), { onclick: () => open(p.path) });
    button.append(thumbnail(p.path), Object.assign(document.createElement('b'), { textContent: p.name }), Object.assign(document.createElement('span'), { textContent: p.path, className: 'dim' }));
    const item = document.createElement('li');
    item.append(button);
    return item;
  }));
}

$('pick').onclick = async () => {
  problem();
  const { path, problem: why } = await (await post('/launch/pick', {})).json();
  if (why) return problem(why);
  open(path);
};
$('by-path').onsubmit = e => { e.preventDefault(); open($('path').value.trim()); };

fetch('/launch').then(r => r.json()).then(state => {
  draw(state);
  problem(state.error);
  if (state.opening) { busy(state.opening); follow(); }
});
