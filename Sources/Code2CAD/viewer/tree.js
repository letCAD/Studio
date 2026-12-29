// the file tree: folders, which fold, models (open on click) and their code files

// 16px icons by file type, drawn in currentColor
const icons = {
  swift:
    '<path d="M2.2 3.1c2.6 2.6 5.3 4.6 8.4 6.2C8.4 7.5 6.6 5.4 5.1 3.3c2.8 2 5.4 4 7.4 5.6.6-2.3-.1-4.5-1.6-6.4 2.9 1.8 4.4 5.2 3.6 8.3 1 1.3 1 2.6.8 3.2-.8-1-2-1.3-3-.8-3.3 1.7-7.6.9-10.4-1.7 3 1.1 6.4.8 8.4-.6-3-1.6-5.7-4.2-7.6-7.8z"/>',
  json: '<path fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" d="M5.5 2.5c-1.6 0-2 .7-2 2v1.8c0 .9-.6 1.7-1.5 1.7.9 0 1.5.8 1.5 1.7v1.8c0 1.3.4 2 2 2m5-11c1.6 0 2 .7 2 2v1.8c0 .9.6 1.7 1.5 1.7-.9 0-1.5.8-1.5 1.7v1.8c0 1.3-.4 2-2 2"/>',
  readme:
    '<circle cx="8" cy="8" r="6.3" fill="none" stroke="currentColor" stroke-width="1.4"/><circle cx="8" cy="5" r="1"/><rect x="7.2" y="6.9" width="1.6" height="4.6" rx=".8"/>',
  md: '<rect x="1" y="3.5" width="14" height="9" rx="1.5" fill="none" stroke="currentColor" stroke-width="1.3"/><path d="M3.5 10.5v-5h1.3L6.3 7.6 7.8 5.5h1.3v5H7.8V7.6L6.3 9.6 4.8 7.6v2.9zM11.6 10.7 9.9 8.5h1.1V5.5h1.3v3h1.1z"/>',
  folder:
    '<path d="M1.5 4c0-.8.6-1.5 1.5-1.5h3.2l1.6 1.6H13c.8 0 1.5.7 1.5 1.5v6.4c0 .8-.7 1.5-1.5 1.5H3c-.9 0-1.5-.7-1.5-1.5z"/>',
  model:
    '<path fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round" d="M8 1.8 13.5 5v6L8 14.2 2.5 11V5zM2.5 5 8 8.2 13.5 5M8 8.2v6"/>',
};
const iconFor = name => (/^readme\.md$/i.test(name) ? 'readme' : name.split('.').pop());
const icon = kind => {
  const span = document.createElement('span');
  span.className = `icon ${kind}`;
  span.innerHTML = `<svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true">${icons[kind] ?? ''}</svg>`;
  return span;
};
// A small picture of the model in a folder as its last build left it, over the model icon, which stays when it was never built.
// They're asked for when they come into view and one at a time, so that a folder of many models doesn't hold up the page.
// The ones here already are shown at once when the list is drawn again
const pictures = new Map(); // path: its picture's address
const waitingPictures = [];
let fetchingPictures = false;
const inView = new IntersectionObserver(entries => {
  for (const { target, isIntersecting } of entries) {
    if (!isIntersecting) continue;
    inView.unobserve(target);
    waitingPictures.push(target);
  }
  fetchPictures();
});
async function fetchPictures() {
  if (fetchingPictures) return;
  fetchingPictures = true;
  while (waitingPictures.length) {
    const span = waitingPictures.shift(),
      path = span.dataset.picture;
    if (!span.isConnected) continue;
    const reply = await fetch(`/thumbnail?path=${encodeURIComponent(path)}`).catch(() => undefined);
    if (!reply?.ok) continue;
    const old = pictures.get(path);
    pictures.set(path, URL.createObjectURL(await reply.blob()));
    for (const s of document.querySelectorAll('.thumbnail')) if (s.dataset.picture === path) showPicture(s);
    if (old) URL.revokeObjectURL(old);
  }
  fetchingPictures = false;
}
function showPicture(span) {
  const image =
    span.querySelector('img') ?? span.appendChild(Object.assign(document.createElement('img'), { alt: '' }));
  image.src = pictures.get(span.dataset.picture);
  span.classList.add('drawn');
}
window.thumbnail = path => {
  const span = icon('model');
  span.classList.add('thumbnail');
  span.dataset.picture = path;
  if (pictures.has(path)) showPicture(span);
  inView.observe(span);
  return span;
};
// after a build of the model in this folder
window.redrawThumbnail = path => {
  for (const s of document.querySelectorAll('.thumbnail'))
    if (s.dataset.picture === path) {
      inView.unobserve(s);
      inView.observe(s);
    }
};
const modelCount = folder => (folder.model ? 1 : 0) + folder.children.reduce((n, child) => n + modelCount(child), 0);

const chevron = '<svg class="chevron" viewBox="0 0 16 16" aria-hidden="true"><path d="M6 3.5 10.5 8 6 12.5"/></svg>';
// The folders folded or unfolded by hand, by path, remembered in this browser. Until then only the open model, what is in it
// and the folders it's in are unfolded, and on the start page, where no model is open, every folder but the models
const folds = JSON.parse(localStorage.getItem('code2cad.folds') ?? '{}');
const within = (path, folder) => `${path}/`.startsWith(`${folder}/`);
const unfolded = (folder, current) =>
  folds[folder.path] ?? (current ? within(current, folder.path) || within(folder.path, current) : !folder.model);
const remember = (path, open) => {
  folds[path] = open;
  localStorage.setItem('code2cad.folds', JSON.stringify(folds));
};
// at.pictures: whether the models have their pictures, by default when there are several to tell apart
window.folderTree = (folder, at) => {
  at.pictures ??= modelCount(folder) > 1;
  const list = document.createElement('ul');
  list.className = 'tree';
  for (const child of folder.children) {
    const item = document.createElement('li');
    const inner = window.folderTree(child, at);
    const fold = Object.assign(document.createElement('button'), { className: 'fold', innerHTML: chevron });
    const set = open => {
      inner.hidden = !open;
      fold.setAttribute('aria-expanded', open);
      if (child.model) fold.ariaLabel = fold.title = `${open ? 'Fold' : 'Unfold'} ${child.name}`;
    };
    const turn = () => {
      remember(child.path, inner.hidden);
      set(inner.hidden);
    };
    fold.onclick = turn;
    set(unfolded(child, at.current));
    let name = fold;
    if (child.model) {
      const current = child.path === at.current;
      name = Object.assign(document.createElement('button'), {
        className: 'model',
        textContent: child.name + '/',
        title: current ? 'The open model' : `Open ${child.name}`,
      });
      name.onclick = current
        ? turn
        : () => {
            remember(child.path, true);
            at.folder(child);
          };
      if (current) name.setAttribute('aria-current', 'true');
      name.prepend(at.pictures ? thumbnail(child.path) : icon('model'));
      const row = Object.assign(document.createElement('div'), { className: 'row-model' });
      row.append(fold, name);
      item.append(row);
    } else {
      fold.classList.add('folder');
      fold.append(icon('folder'), child.name + '/');
      item.append(fold);
    }
    name.dataset.path = child.path;
    if (inner.children.length) item.append(inner);
    else fold.classList.add('empty');
    list.append(item);
  }
  for (const file of folder.files) {
    const path = `${folder.path}/${file}`;
    const button = Object.assign(document.createElement('button'), {
      className: 'file',
      textContent: file,
      title: path,
      onclick: () => at.file(path, folder),
    });
    button.dataset.path = path;
    button.prepend(icon(iconFor(file)));
    const item = document.createElement('li');
    item.append(button);
    list.append(item);
  }
  return list;
};
