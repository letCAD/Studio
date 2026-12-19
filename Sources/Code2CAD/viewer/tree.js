// the file tree: folders, models (open on click) and their code files

// 16px icons by file type, drawn in currentColor
const icons = {
  swift: '<path d="M2.2 3.1c2.6 2.6 5.3 4.6 8.4 6.2C8.4 7.5 6.6 5.4 5.1 3.3c2.8 2 5.4 4 7.4 5.6.6-2.3-.1-4.5-1.6-6.4 2.9 1.8 4.4 5.2 3.6 8.3 1 1.3 1 2.6.8 3.2-.8-1-2-1.3-3-.8-3.3 1.7-7.6.9-10.4-1.7 3 1.1 6.4.8 8.4-.6-3-1.6-5.7-4.2-7.6-7.8z"/>',
  json: '<path fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" d="M5.5 2.5c-1.6 0-2 .7-2 2v1.8c0 .9-.6 1.7-1.5 1.7.9 0 1.5.8 1.5 1.7v1.8c0 1.3.4 2 2 2m5-11c1.6 0 2 .7 2 2v1.8c0 .9.6 1.7 1.5 1.7-.9 0-1.5.8-1.5 1.7v1.8c0 1.3-.4 2-2 2"/>',
  readme: '<circle cx="8" cy="8" r="6.3" fill="none" stroke="currentColor" stroke-width="1.4"/><circle cx="8" cy="5" r="1"/><rect x="7.2" y="6.9" width="1.6" height="4.6" rx=".8"/>',
  md: '<rect x="1" y="3.5" width="14" height="9" rx="1.5" fill="none" stroke="currentColor" stroke-width="1.3"/><path d="M3.5 10.5v-5h1.3L6.3 7.6 7.8 5.5h1.3v5H7.8V7.6L6.3 9.6 4.8 7.6v2.9zM11.6 10.7 9.9 8.5h1.1V5.5h1.3v3h1.1z"/>',
  folder: '<path d="M1.5 4c0-.8.6-1.5 1.5-1.5h3.2l1.6 1.6H13c.8 0 1.5.7 1.5 1.5v6.4c0 .8-.7 1.5-1.5 1.5H3c-.9 0-1.5-.7-1.5-1.5z"/>',
  model: '<path fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round" d="M8 1.8 13.5 5v6L8 14.2 2.5 11V5zM2.5 5 8 8.2 13.5 5M8 8.2v6"/>',
};
const iconFor = name => /^readme\.md$/i.test(name) ? 'readme' : name.split('.').pop();
const icon = kind => {
  const span = document.createElement('span');
  span.className = `icon ${kind}`;
  span.innerHTML = `<svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true">${icons[kind] ?? ''}</svg>`;
  return span;
};
window.folderTree = (folder, at) => {
  const list = document.createElement('ul');
  list.className = 'tree';
  for (const child of folder.children) {
    const item = document.createElement('li');
    const name = child.model
      ? Object.assign(document.createElement('button'), { className: 'model', textContent: child.name + '/', title: `Open ${child.name}`, onclick: () => at.folder(child) })
      : Object.assign(document.createElement('span'), { className: 'folder', textContent: child.name + '/' });
    name.prepend(icon(child.model ? 'model' : 'folder'));
    name.dataset.path = child.path;
    if (child.path === at.current) name.setAttribute('aria-current', 'true');
    item.append(name);
    const inner = window.folderTree(child, at);
    if (inner.children.length) item.append(inner);
    list.append(item);
  }
  for (const file of folder.files) {
    const path = `${folder.path}/${file}`;
    const button = Object.assign(document.createElement('button'), { className: 'file', textContent: file, title: path, onclick: () => at.file(path, folder) });
    button.dataset.path = path;
    button.prepend(icon(iconFor(file)));
    const item = document.createElement('li');
    item.append(button);
    list.append(item);
  }
  return list;
};
