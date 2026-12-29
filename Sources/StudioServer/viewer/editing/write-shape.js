// What the shape tools write: a call in the code of a part
import { page } from '../page.js';
import { post } from '../helpers.js';
import { showCode } from '../code/code-pane.js';
import { loadCode } from '../code/load-code.js';
import { keepHistory, saveAll } from './history.js';

// what a hole or a sketch needs to know of the code of a part, or what is wrong
export async function holeLook(owner) {
  const reply = await post('/hole', { owner }).catch(() => undefined);
  return !reply
    ? "The builder isn't running"
    : reply.ok
      ? reply.json()
      : reply.status === 409
        ? reply.text()
        : 'Restart the viewer to change shapes';
}

// gives what is wrong, or nothing
export async function writeShape(path, asked) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = await saveAll())) return;
      const reply = await post(path, asked);
      if (!reply.ok) {
        problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to change shapes';
        return;
      }
      const { edits, file, find } = await reply.json();
      keepHistory([...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, bevel: true }], []);
      await loadCode(page.codeVersion);
      showCode(file, find);
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}
