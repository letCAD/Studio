// The numbers in the code: where each size has its own, what is not written there yet, and saving them
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { currentSizes, inputs } from '../model/sizes.js';
import { sizeLabels } from '../tools.js';

// a size's `var field: Double = value` line, found by the server (StudioCore's SizePlaces), with what the last commit had
export function placeOf(key) {
  const place = page.workedOut.places[key];
  return (
    place && {
      file: place.file,
      line: place.line,
      column: place.column,
      text: place.text,
      old: place.old,
      committed: place.committed,
      cases: place.cases,
    }
  );
}

// a value in the code as a number, true is 1 and an enum's case its place; and a number as the code has it, true or false
// where one of those was
const sizeNumber = (text, cases) => (cases ? cases.indexOf(text) : ({ true: 1, false: 0 }[text] ?? Number(text)));
const sizeText = (value, { old, cases }) =>
  cases ? cases[value] : old === 'true' || old === 'false' ? String(value !== 0) : String(Number(value.toFixed(6)));

// slider values that the Swift files don't have yet
export function unsaved() {
  return Object.entries(currentSizes()).flatMap(([key, value]) => {
    const place = placeOf(key);
    return place && sizeNumber(place.old, place.cases) !== value ? [{ ...place, new: sizeText(value, place) }] : [];
  });
}

export function showTrials() {
  page.drawnTrials = JSON.stringify(currentSizes());
  for (const place of unsaved()) {
    if (place.file !== page.shownFile) continue;
    const row = $('source').children[place.line];
    const number = row.querySelector(`:is(var, b)[data-column="${place.column}"]`);
    if (!number) continue;
    row.classList.add('trial');
    row.dataset.file = number.dataset.file = number.textContent;
    number.textContent = place.new;
  }
}

// all of them or none
export async function saveNumbers(edits) {
  const reply = await post('/numbers', edits).catch(() => undefined);
  if (!reply?.ok) {
    page.notice = !reply
      ? "Not saved, the builder isn't running"
      : reply.status === 409
        ? 'Not saved, the code changed in the meantime'
        : 'Not saved, restart the viewer first';
    return false;
  }
  for (const edit of edits) {
    const lines = page.code.get(edit.file).split('\n');
    const line = lines[edit.line];
    lines[edit.line] = line.slice(0, edit.column) + edit.new + line.slice(edit.column + edit.old.length);
    page.code.set(edit.file, lines.join('\n'));
    for (const [key, i] of inputs) {
      const place = page.workedOut.places[key];
      if (place?.file !== edit.file || place.line !== edit.line) continue;
      // the code says so from now on, not only once it is built: changed back before that, it is written again
      place.old = edit.new;
      i.number.value = i.slider.value = i.standard = sizeNumber(edit.new, place.cases);
    }
  }
  sizeLabels.values();
  return true;
}
