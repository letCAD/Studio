// What the page says while something is built: the text and the steps over the model, and the messages
import { page } from '../page.js';
import { $ } from '../helpers.js';

// text over the model until the new draft is on screen, or nothing to hide it
export function loading(text) {
  document.querySelector('main').classList.toggle('loading', !!text);
  if (text) $('loader').querySelector('b').textContent = text;
}

// the loader's steps and a bar for all of them, timed by how long each took last time
const stepWeight = { compile: 30, shapes: 10, mesh: 3, references: 1, checks: 5, requirements: 3, load: 1 }; // seconds, before a build has been timed

function stepDone(s) {
  if (s.total > 1) return s.done / s.total;
  if (s.elapsed == null) return 0;
  return s.expected ? Math.min(s.elapsed / s.expected, 0.95) : 1 - Math.exp(-s.elapsed / (stepWeight[s.key] ?? 5)); // untimed creeps on
}
export function drawSteps(steps) {
  $('loader').classList.toggle('steps', !!steps?.length);
  if (!steps?.length) return $('loader').querySelector('ol').replaceChildren();
  let all = 0,
    done = 0;
  for (const s of steps) {
    const weight = s.expected || stepWeight[s.key] || 1;
    all += weight;
    done += s.state === 'done' ? weight : s.state === 'active' ? weight * stepDone(s) : 0;
  }
  $('loader').querySelector('.bar i').style.width = `${((done / all) * 100).toFixed(1)}%`;
  const seconds = t => (t < 60 ? `${Math.round(t)} s` : `${Math.floor(t / 60)} min ${Math.round(t % 60)} s`);
  $('loader')
    .querySelector('ol')
    .replaceChildren(
      ...steps.map(s => {
        const item = Object.assign(document.createElement('li'), { className: s.state });
        const note =
          s.state === 'active'
            ? s.total > 1
              ? `${Math.min(s.done + 1, s.total)} of ${s.total}`
              : s.elapsed != null
                ? seconds(s.elapsed) + (s.expected ? ` of ~${seconds(s.expected)}` : '')
                : ''
            : s.state === 'pending' && s.expected >= 1
              ? `~${seconds(s.expected)}`
              : '';
        item.append(
          document.createElement('i'),
          Object.assign(document.createElement('span'), { textContent: s.label }),
          Object.assign(document.createElement('small'), { textContent: note }),
        );
        return item;
      }),
    );
}

export function offline(on) {
  if (page.switching) return;
  if (on) loading();
  $('offline').hidden = !on;
  if (!on) return;
  $('status').className = 'bad';
  $('status').textContent = "The builder isn't running";
}

export function showMessages(lines) {
  $('messages').replaceChildren(
    ...lines.map(([kind, text]) => Object.assign(document.createElement('li'), { className: kind, textContent: text })),
  );
}
