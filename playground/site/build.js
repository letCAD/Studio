// Vercel runs this for each deployment: takes what `make playground` published for the same commit, tries it, and
// writes in prepared.json which snapshot a visitor's machine is made from
import { cpSync, readdirSync, writeFileSync } from 'node:fs';
import { deleteOthers, prepare, start, until } from './machine.js';

const { VERCEL_ENV, VERCEL_GIT_REPO_OWNER, VERCEL_GIT_REPO_SLUG, VERCEL_GIT_COMMIT_SHA } = process.env;
const seconds = (ms) => `${(ms / 1000).toFixed(1)} s`;

// each has its picture
const pictures = '../../Sources/Code2CAD/viewer/examples';
const examples = readdirSync('../../Examples').filter((name) => !name.startsWith('.')).sort();
cpSync(pictures, 'public/examples', { recursive: true });
writeFileSync('public/examples.json', JSON.stringify(examples));

// The address of main is public. While it's a trial machines only start on a preview, which Vercel shows to its owner alone
if (VERCEL_ENV !== 'preview') {
  writeFileSync('prepared.json', '{}');
  console.log('Without machines, as this is not a preview');
  process.exit();
}

const archive = `https://github.com/${VERCEL_GIT_REPO_OWNER}/${VERCEL_GIT_REPO_SLUG}/releases/download/playground/${VERCEL_GIT_COMMIT_SHA}.tar.gz`;
console.log(`Waiting for ${archive}`);
for (const end = Date.now() + 25 * 60_000; !(await fetch(archive, { method: 'HEAD' })).ok; await new Promise((done) => setTimeout(done, 15_000))) {
  if (Date.now() > end) throw new Error('It is not there: run make playground on this commit, then deploy again');
}

let began = Date.now();
const snapshot = await prepare(archive);
console.log(`Prepared in ${seconds(Date.now() - began)}`);

const { sandbox, url, times } = await start(snapshot, 'cube');
try {
  console.log(`A machine started in ${seconds(times.machine)}, with the model in ${seconds(times.model)}`);
  const { report } = await until(url, (state) => state.current && state.report?.draft === false);
  began = Date.now();
  const moved = await fetch(`${url}/build`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Origin: url },
    body: '{"edgeRounding": 12}',
  });
  if (!moved.ok) throw new Error(`A slider can't be moved: ${moved.status}`);
  await until(url, (state) => state.current && !state.building && state.report?.draft === false && state.report.id !== report.id);
  console.log(`A slider moved: ${seconds(Date.now() - began)}`);
  // nobody should leave a key there
  const ask = await fetch(`${url}/ask`);
  if (ask.status !== 404) throw new Error(`Ask is there: ${ask.status}`);
} finally {
  await sandbox.stop();
}
await deleteOthers(snapshot);
writeFileSync('prepared.json', JSON.stringify({ snapshot, examples }));
