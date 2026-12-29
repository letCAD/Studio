// What the shape tools write: a call in the code of a part
import { page } from '../page.js';
import { post } from '../helpers.js';
import { showCode } from '../code/code-pane.js';
import { beforeWriting, expectNothing, expectStep, onlySketch, placeToWrite } from '../code/step-back.js';
import { loadCode } from '../code/load-code.js';
import { keepHistory, saveAll } from './history.js';

// what a hole or a sketch needs to know of the code of a part, or what is wrong
export async function holeLook(owner) {
  if (onlySketch(owner)) return onlySketch(owner);
  const reply = await post('/hole', { owner, after: placeToWrite(owner) }).catch(() => undefined);
  return !reply
    ? "The builder isn't running"
    : reply.ok
      ? reply.json()
      : reply.status === 409
        ? reply.text()
        : 'Restart the viewer to change shapes';
}

// gives what is wrong, or nothing. The call goes after the step the part is shown at, or at the end
export async function writeShape(path, asked) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = onlySketch(asked.owner) ?? (await saveAll()))) return;
      const after = placeToWrite(asked.owner);
      if (after) await beforeWriting(asked.owner);
      const at = after && { owner: asked.owner, step: after.step + 1 };
      if (at) expectStep(at.owner, at.step);
      const reply = await post(path, { ...asked, after });
      if (!reply.ok) {
        expectNothing();
        problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to change shapes';
        return;
      }
      const { edits, file, find } = await reply.json();
      keepHistory(
        [...page.history.undo, { renamed: true, edits, parts: {}, labels: {}, files: {}, bevel: true, at }],
        [],
      );
      await loadCode(page.codeVersion);
      showCode(file, find);
    })
    .catch(() => {
      problem = "The builder isn't running";
    });
  await page.queue;
  return problem;
}

// The steps that the eyes in the list turned off become comments, and those turned on again code
export const keepSteps = (asked, writing) => writeSteps('/steps/off', asked, writing);
export const removeStep = (asked, writing) => writeSteps('/steps/remove', asked, writing);
export const moveStep = (asked, writing) => writeSteps('/steps/move', asked, writing);

// One step of the history. writing: called just before, once what is typed is saved. Gives what is wrong, or nothing
async function writeSteps(path, asked, writing) {
  let problem;
  page.queue = page.queue
    .then(async () => {
      if ((problem = await saveAll())) return;
      writing();
      const reply = await post(path, asked);
      if (!reply.ok) {
        expectNothing();
        problem = reply.status === 409 ? await reply.text() : 'Restart the viewer to change the steps';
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
