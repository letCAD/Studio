// the file tree: folders, models (open on click) and their code files
window.folderTree = (folder, at) => {
  const list = document.createElement('ul');
  list.className = 'tree';
  for (const child of folder.children) {
    const item = document.createElement('li');
    const name = child.model
      ? Object.assign(document.createElement('button'), { className: 'model', textContent: child.name + '/', title: `Open ${child.name}`, onclick: () => at.folder(child) })
      : Object.assign(document.createElement('span'), { textContent: child.name + '/' });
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
    const item = document.createElement('li');
    item.append(button);
    list.append(item);
  }
  return list;
};
