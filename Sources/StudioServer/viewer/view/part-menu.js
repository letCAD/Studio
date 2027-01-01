// The menu of a part, by a right-click on the model or its row, and the one to add a part
import { page } from '../page.js';
import { $, spoken } from '../helpers.js';
import { problems } from '../building/checks.js';
import { drawExport, showExport } from '../building/export.js';
import { besides, crosses } from '../editing/copy.js';
import { addPart, askToAdd, deletePart, referPart, sayCopied } from '../editing/parts.js';
import { showOpenMenu } from '../model/open-model.js';
import { edgeRule, renamer, repeater, tester } from '../tools.js';
import { isolate } from './selection.js';

let nameProblem = ''; // why the part the menu is open for can't be renamed

export function openMenu(name, e) {
  page.menuPart = name;
  const menu = $('menu');
  menu.firstChild.textContent = name.replaceAll('_', ' ').replace(/^./, c => c.toUpperCase());
  nameProblem = '';
  drawMenu();
  checkName();
  $('isolate').lastChild.textContent = page.isolated?.part === name ? 'Show all' : 'Isolate';
  const isReference = !!page.shown.report?.references.some(p => p.name === name);
  $('reference').lastChild.textContent = isReference ? 'Make this part' : 'Use as reference only';
  $('reference').title = isReference
    ? 'A part you make: exported, checked and tested'
    : 'Only shown, not made: the other parts are still checked against it';
  $('reference').classList.toggle('dashed', !isReference);
  const made = tester.madeOfChoice(name),
    row = $('made-of');
  row.querySelector('select')?.remove();
  row.hidden = !made;
  if (made) {
    made.addEventListener('change', () => {
      menu.hidden = true;
    });
    row.append(made);
  }
  const piece = page.pieces.find(p => p.name === name);
  for (const b of menu.querySelectorAll('[data-mirror]')) {
    const { mirror: axis, title } = b.dataset;
    b.disabled = !piece || crosses(piece, axis);
    b.title = b.disabled ? "It's in the middle, so the mirrored one would be in it" : title;
  }
  menu.hidden = false;
  menu.style.left = `${Math.min(e.clientX, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${Math.min(e.clientY, innerHeight - menu.offsetHeight - 8)}px`;
  $('isolate').focus();
}

// asked again when the state changes while the menu is open: a part can be renamed as soon as the model is built
export function checkName() {
  const name = page.menuPart;
  renamer.check(name).then(({ problem }) => {
    if (page.menuPart !== name || (problem ?? '') === nameProblem) return;
    nameProblem = problem ?? '';
    drawMenu();
  });
}

// a draft has no threads, so only the exact model can be exported
export function drawMenu() {
  drawExport();
  $('rename').disabled = !!nameProblem;
  const { report, building } = page.shown;
  const ready = report && !report.draft && building !== 'code' && building !== 'draft';
  $('export-3mf').disabled = $('export-stl').disabled = $('export-step').disabled = !ready;
  $('export-3mf').hidden = !report?.parts.some(p => p.name === page.menuPart); // for slicers, so only what is printed
  $('menu').lastChild.textContent = !ready
    ? building
      ? 'Ready when the exact model is built'
      : 'Press Rebuild first, this is only a draft'
    : nameProblem || (problems(report).length ? 'Some checks failed, see the list on the left' : '');
}

$('isolate').onclick = () => {
  $('menu').hidden = true;
  isolate({ part: page.menuPart });
};
$('rename').onclick = () => {
  const at = $('menu').getBoundingClientRect();
  $('menu').hidden = true;
  renamer.open(page.menuPart, { left: at.left + 15, top: at.top + 13 });
};
$('reference').onclick = () => {
  $('menu').hidden = true;
  referPart(page.menuPart);
};
$('duplicate').onclick = () => {
  $('menu').hidden = true;
  const piece = page.pieces.find(p => p.name === page.menuPart);
  if (piece) sayCopied(page.menuPart, { duplicate: { by: besides(piece, page.pieces) } });
};
for (const b of $('menu').querySelectorAll('[data-mirror]'))
  b.onclick = () => {
    $('menu').hidden = true;
    sayCopied(page.menuPart, { mirror: { axis: b.dataset.mirror } });
  };
$('repeat-part').onclick = async () => {
  $('menu').hidden = true;
  const part = page.menuPart,
    problem = page.shown.report?.focus ? 'Show all parts first' : await repeater.open(part);
  if (problem) edgeRule.say(`${spoken(part)} can't be repeated. ${problem}`);
};
$('delete-part').onclick = () => {
  $('menu').hidden = true;
  deletePart(page.menuPart);
};
$('test-part').onclick = () => {
  $('menu').hidden = true;
  tester.add(page.menuPart);
};

addEventListener(
  'pointerdown',
  e => {
    for (const id of ['menu', 'file-menu', 'add-menu']) if (!$(id).contains(e.target)) $(id).hidden = true;
    if (!$('export-menu').contains(e.target) && !$('export').contains(e.target)) showExport(false);
    if (!$('open-menu').contains(e.target) && !$('open').contains(e.target)) showOpenMenu(false);
  },
  true,
);

export const addButton = Object.assign(document.createElement('button'), {
  id: 'add-part',
  textContent: '+',
  title: 'Add a part',
  ariaLabel: 'Add a part',
  ariaHasPopup: 'menu',
});
addButton.onclick = () => {
  const at = addButton.getBoundingClientRect();
  openAddMenu(at.left, at.bottom + 4);
};
// also by a right-click where there is no part, on the model's background and in the list
$('layers').addEventListener('contextmenu', e => {
  if (e.defaultPrevented || e.target.closest('.layer, label, button')) return;
  e.preventDefault();
  openAddMenu(e.clientX, e.clientY);
});
export async function openAddMenu(left, top) {
  if (!page.shown.report) return;
  const menu = $('add-menu'),
    choices = [...menu.querySelectorAll('button')];
  menu.hidden = false;
  menu.style.left = `${(left = Math.min(left, innerWidth - menu.offsetWidth - 8))}px`;
  menu.style.top = `${(top = Math.min(top, innerHeight - menu.offsetHeight - 8))}px`;
  menu.lastChild.textContent = '';
  for (const b of choices) b.disabled = true;
  const { names, problem } =
    page.isolated || page.shown.report?.focus ? { problem: 'Show all parts first' } : await askToAdd({});
  menu.lastChild.textContent = problem ?? '';
  for (const b of choices) {
    b.disabled = !!problem;
    b.onclick = () => {
      menu.hidden = true;
      renamer.type(
        names[b.dataset.shape],
        { left: left + 15, top: top + 13 },
        name => addPart(b.dataset.shape, name),
        'Adding…',
      );
    };
  }
  if (!problem && !menu.hidden) choices[0].focus();
}
