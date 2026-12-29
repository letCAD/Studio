// The file tree on the left: the models of the package, their files, and what git says of them
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { showCode } from '../code/code-pane.js';
import { switchTo } from './open-model.js';
import { offerSide, sideButton, toggleCode } from '../view/panels.js';

// right-click a file or folder in the tree
let menuPath;
$('side-files').addEventListener('contextmenu', e => {
  const item = e.target.closest('[data-path]');
  if (!item) return;
  e.preventDefault();
  menuPath = item.dataset.path;
  const menu = $('file-menu');
  menu.firstChild.textContent = menuPath.split('/').pop();
  menu.hidden = false;
  menu.style.left = `${Math.min(e.clientX, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${Math.min(e.clientY, innerHeight - menu.offsetHeight - 8)}px`;
  $('reveal').focus();
});
$('reveal').onclick = () => {
  $('file-menu').hidden = true;
  post('/reveal', { path: menuPath });
};
$('copy-path').onclick = () => {
  $('file-menu').hidden = true;
  navigator.clipboard.writeText(menuPath).catch(() => {
    // some browsers refuse the clipboard API, the old copy still works
    const text = Object.assign(document.createElement('textarea'), { value: menuPath });
    document.body.append(text);
    text.select();
    document.execCommand('copy');
    text.remove();
  });
};

export const otherFiles = new Map(); // files outside the model, by path: read-only
export async function drawFolders() {
  const { current, top, changes } = await (await fetch('/folders')).json();
  if (!top) return;
  page.modelFolder = current;
  page.topFolder = top.name;
  page.topPath = top.path;
  $('side-files').replaceChildren(
    folderTree({ ...top, children: [top], files: [] }, { current, folder: switchTo, file: openFile }),
  );
  markGit(changes);
  offerSide('files');
}
// uncommitted files, and the folders they're in, marked in the tree
const gitNames = { M: 'Changed', A: 'Added', U: 'Not in git yet', D: 'Deleted' };
function markGit(changes) {
  const paths = Object.keys(changes ?? {});
  for (const node of $('side-files').querySelectorAll('[data-path]')) {
    const path = node.dataset.path;
    const letter = changes?.[path] ?? (paths.some(p => p.startsWith(path + '/')) ? '•' : null);
    if (letter) node.dataset.git = letter;
    else delete node.dataset.git;
    if (node.classList.contains('file'))
      node.title = letter && letter !== '•' ? `${path}, ${gitNames[letter] ?? letter}` : path;
  }
}
export async function refreshGit() {
  if (sideButton('files').hidden || page.switching) return;
  const reply = await fetch('/folders').catch(() => undefined);
  if (reply?.ok) markGit((await reply.json()).changes);
}

// the model's own files in their tab, others read-only, another model's after switching to it
export async function openFile(path, folder) {
  toggleCode(true);
  const name = path.slice(path.lastIndexOf('/') + 1);
  const inside = path.slice(0, path.lastIndexOf('/')) === page.modelFolder;
  while (inside && !page.code.size) await new Promise(r => setTimeout(r, 100)); // just opened, the code is on its way
  if (inside && page.code.has(name)) return showCode(name);
  if (folder?.model && folder.path !== page.modelFolder) return switchTo(folder, path);
  const reply = await fetch('/file?path=' + encodeURIComponent(path));
  if (!reply.ok) return;
  const top = page.topFolder;
  otherFiles.clear();
  otherFiles.set(path, {
    text: await reply.text(),
    label: path.includes(`/${top}/`) ? path.slice(path.indexOf(`/${top}/`) + top.length + 2) : name,
  });
  showCode(path);
}
export function markTreeFile() {
  for (const b of $('side-files').querySelectorAll('.file')) {
    const on = b.dataset.path === page.shownFile || b.dataset.path === `${page.modelFolder}/${page.shownFile}`;
    on ? b.setAttribute('aria-current', 'true') : b.removeAttribute('aria-current');
  }
}
