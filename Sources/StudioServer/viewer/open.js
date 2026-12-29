// The start page: open a recent model, an example or a folder, or make a new one. It has no modules, and shares tree.js with the viewer
const $ = id => document.getElementById(id);
const post = (path, value) =>
  fetch(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(value) });

function problem(text) {
  $('problem').hidden = !text;
  $('problem').textContent = text ?? '';
}

function busy(name) {
  $('opening').hidden = !name;
  $('opening').querySelector('b').textContent = name ? `Opening ${name}…` : '';
  $('start').inert = !!name;
  if (!name) document.querySelector('.tiles [aria-busy]')?.removeAttribute('aria-busy');
}

const openProject = path => path && launch('/launch/open', { path });

// what the server opens it names in its answer, or it says why it can't
async function launch(address, value) {
  problem();
  const reply = await post(address, value).catch(() => undefined);
  if (!reply?.ok) return problem(reply ? await reply.text() : "Studio isn't running any more. Start it again");
  busy((await reply.json()).name);
  follow();
}

// the start page turns into the viewer on the same port once the project is compiled
async function follow() {
  while (true) {
    await new Promise(r => setTimeout(r, 500));
    const reply = await fetch('/launch').catch(() => undefined);
    if (reply?.ok) {
      const state = await reply.json();
      if (state.error) {
        busy();
        problem(state.error);
        return draw(state);
      }
      continue;
    }
    if ((await fetch('/state').catch(() => undefined))?.ok) return location.reload();
  }
}

// a model as its picture with its name below
function tile(name, picture, title, go) {
  const button = Object.assign(document.createElement('button'), {
    title,
    onclick: () => {
      button.setAttribute('aria-busy', 'true');
      go();
    },
  });
  button.append(picture, Object.assign(document.createElement('span'), { className: 'name', textContent: name }));
  const item = document.createElement('li');
  item.append(button);
  return item;
}

function draw(state) {
  $('models').hidden = !state.top;
  if (state.top) {
    $('models').querySelector('h2').textContent = `Models in ${state.top.name}`;
    $('models').querySelector('.tree')?.remove();
    $('models').append(
      folderTree(state.top, { current: '', folder: f => openProject(f.path), file: path => openProject(path) }),
    );
  }
  $('recent').hidden = !state.recent.length;
  $('recent')
    .querySelector('ul')
    .replaceChildren(
      ...state.recent.map(p => {
        const item = tile(p.name, thumbnail(p.path), p.path, () => openProject(p.path));
        // the folder it's in tells two of one name apart
        if (state.recent.some(other => other !== p && other.name === p.name)) {
          /** @type {any} */ (item.firstChild).append(
            Object.assign(document.createElement('small'), { textContent: p.path.split('/').at(-2) }),
          );
        }
        return item;
      }),
    );
  $('examples').hidden = !state.examples.length;
  $('examples').querySelector('small').textContent = `open as a copy in ${state.saved}`;
  $('examples')
    .querySelector('ul')
    .replaceChildren(
      ...state.examples.map(({ name, title }) => {
        const picture = Object.assign(document.createElement('span'), { className: 'thumbnail icon drawn' });
        picture.append(
          Object.assign(document.createElement('img'), { src: `examples/${name}.png`, alt: '', loading: 'lazy' }),
        );
        return tile(title, picture, '', () => launch('/launch/example', { name }));
      }),
    );
  $('name').value = state.name;
  $('new-project').querySelector('small').textContent = `Saved in ${state.saved}`;
}

$('new').onclick = () => {
  const shown = $('new-project').hidden;
  $('new-project').hidden = !shown;
  $('new').setAttribute('aria-expanded', shown);
  problem();
  if (shown) $('name').select();
};
$('new-project').onsubmit = e => {
  e.preventDefault();
  launch('/launch/new', { name: $('name').value });
};
$('new-project').onkeydown = e => {
  if (e.key === 'Escape') {
    $('new').click();
    $('new').focus();
  }
};
$('pick').onclick = async () => {
  problem();
  const { path, problem: why } = await (await post('/launch/pick', {})).json();
  if (!why) return openProject(path);
  // there is no window to choose it in here, so its path is typed
  $('by-path').hidden = false;
  $('path').focus();
};
$('by-path').onsubmit = e => {
  e.preventDefault();
  openProject($('path').value.trim());
};

fetch('/launch')
  .then(r => r.json())
  .then(state => {
    draw(state);
    problem(state.error);
    if (state.opening) {
      busy(state.opening);
      follow();
    }
  });
