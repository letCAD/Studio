// The templates: named versions of a solid in the code, `static var rake: Fin { Fin(height: 118) }`, found by the server
// (StudioCore's TemplateCode). Choosing one moves the sliders to its values, and they can be moved on from there
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { changeSizes, inputs } from './sizes.js';

let drawn = '';

const isAt = template =>
  !template.problem &&
  Object.entries(template.values).every(([key, value]) => Number(inputs.get(key)?.number.value) === value);

// the one the sizes are at: the one chosen, or else the one that says the most
function current(templates) {
  const at = templates.filter(isAt);
  return (
    at.find(t => t.name === page.templatesChosen.get(t.owner)) ??
    at.sort((a, b) => Object.keys(b.values).length - Object.keys(a.values).length)[0]
  );
}

// after a step back or forward the sizes started from what they are at now, if that is a template
export function templatesStepped() {
  const templates = page.workedOut.templates;
  for (const owner of new Set(templates.map(t => t.owner))) {
    page.templatesChosen.delete(owner);
    const at = current(templates.filter(t => t.owner === owner));
    if (at) page.templatesChosen.set(owner, at.name);
  }
  drawTemplates();
}

// called whenever a size moves
export function drawTemplates() {
  const types = new Map();
  for (const t of page.workedOut.templates) types.set(t.owner, [...(types.get(t.owner) ?? []), t]);
  const shown = [...types].map(([owner, templates]) => {
    const at = current(templates);
    const from = templates.find(t => t.name === page.templatesChosen.get(owner) && !t.problem);
    const notes = templates.filter(t => t.problem).map(t => `${t.label} can't be chosen. ${t.problem}`);
    if (at?.stays.length) {
      const names = at.stays.map(key => inputs.get(key)?.label ?? key).join(', ');
      notes.unshift(`${at.label} doesn't set ${names}, which stays as it was`);
    }
    return { owner, templates, at: at?.name ?? '', none: from ? `${from.label}, changed` : 'Choose…', notes };
  });
  const now = JSON.stringify(shown);
  if (now === drawn) return; // the menu may be open
  drawn = now;
  $('templates').hidden = !shown.length;
  $('templates').replaceChildren(...shown.flatMap(type => menu(type, shown.length > 1)));
}

function menu({ owner, templates, at, none, notes }, several) {
  const id = `template:${owner}`;
  const label = Object.assign(document.createElement('label'), {
    htmlFor: id,
    textContent: several ? `${owner} template` : 'Template',
  });
  const select = Object.assign(document.createElement('select'), {
    id,
    title: 'Moves the sliders to the values of a named version in your code',
  });
  const option = (value, textContent, disabled) =>
    Object.assign(document.createElement('option'), { value, textContent, disabled });
  if (!at) select.append(option('', none, true));
  select.append(...templates.map(t => option(t.name, t.label, !!t.problem)));
  select.value = at;
  select.onchange = () => {
    const template = templates.find(t => t.name === select.value);
    page.templatesChosen.set(owner, template.name);
    changeSizes(template.values);
    $(id)?.focus(); // the menu was made again
  };
  return [label, select, ...notes.map(textContent => Object.assign(document.createElement('p'), { textContent }))];
}
