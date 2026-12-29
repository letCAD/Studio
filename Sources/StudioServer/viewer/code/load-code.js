// The model's code from the server, and what is worked out from it there
import { page } from '../page.js';
import { drawCode } from './code-pane.js';
import { codeOfStep } from './step-back.js';
import { newFiles } from '../editing/parts.js';
import { paintColors } from '../model/colours.js';
import { refreshGit } from '../model/files.js';
import { drawRequirements } from '../model/requirements.js';
import { drawSizes, filterSizes } from '../model/sizes.js';
import { codeSteps } from '../tools.js';

// a commit doesn't change the files, so look again when coming back to the page
addEventListener('focus', () => {
  if (page.codeVersion !== undefined && !page.switching) loadCode(page.codeVersion);
}); // loadCode also marks the tree

export async function loadCode(version) {
  const files = await (await fetch('/code')).json();
  page.codeVersion = version;
  page.code = new Map(files.filter(f => f.name !== 'main.swift').map(f => [f.name, f.text]));
  page.gitLines = new Map(files.map(f => [f.name, f.git]));
  while (!page.code.has(page.shownFile) && newFiles.has(page.shownFile)) {
    // renamed, maybe twice
    const old = page.shownFile;
    page.shownFile = newFiles.get(old);
    newFiles.delete(old);
  }
  newFiles.clear();
  codeOfStep();
  refreshGit();
  await loadWorkedOut();
  drawCode();
}

// what the page shows beside the model, worked out on the server in StudioCore, as the Mac app works it out
export async function loadWorkedOut() {
  const reply = await fetch('/view').catch(() => undefined);
  if (!reply?.ok) return;
  page.workedOut = await reply.json();
  codeSteps.refresh();
  paintColors(); // also the sliders' colours
  filterSizes();
  drawSizes(); // changed or not comes from the last commit
  drawRequirements();
}
