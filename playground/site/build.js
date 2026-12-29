// Vercel runs this for each deployment: takes what `make playground` published for the same code, tries it, and
// writes in prepared.json which snapshot a visitor's machine is made from
import { execFileSync } from 'node:child_process';
import { cpSync, readdirSync, writeFileSync } from 'node:fs';
import { deleteOthers, prepare, start, until } from './machine.js';

const { VERCEL_ENV, VERCEL_GIT_REPO_OWNER, VERCEL_GIT_REPO_SLUG, VERCEL_PROJECT_PRODUCTION_URL } = process.env;
const seconds = (ms) => `${(ms / 1000).toFixed(1)} s`;

// each has its picture
const pictures = '../../Sources/StudioServer/viewer/examples';
const examples = readdirSync('../../Examples').filter((name) => !name.startsWith('.')).sort();
cpSync(pictures, 'public/examples', { recursive: true });

// what the public page has now: its snapshot is in use, so it stays
const reply = await fetch(`https://${VERCEL_PROJECT_PRODUCTION_URL}/machine.json`);
const live = reply.ok ? await reply.json() : {};
const isKnown = reply.ok || reply.status === 404; // it may have none yet

const version = execFileSync('sh', ['../version.sh'], { encoding: 'utf8' }).trim();
const archive = `https://github.com/${VERCEL_GIT_REPO_OWNER}/${VERCEL_GIT_REPO_SLUG}/releases/download/playground/${version}.tar.gz`;
const isThere = async () => (await fetch(archive, { method: 'HEAD' })).ok;
let machine = { version, examples };
let began;
if (live.version === version) {
  machine = live;
  console.log('The public page has this machine already');
} else if (VERCEL_ENV === 'production' && live.snapshot && !(await isThere())) {
  // Studio changes more often than the playground's machine is made
  machine = live;
  console.log(`There is no ${archive}, so the public page keeps the machine it has`);
} else {
  console.log(`Waiting for ${archive}`);
  for (const end = Date.now() + (VERCEL_ENV === 'production' ? 0 : 25 * 60_000); !(await isThere()); await new Promise((done) => setTimeout(done, 15_000))) {
    if (Date.now() > end) throw new Error('It is not there: run make playground on this code, then deploy again');
  }
  began = Date.now();
  machine.snapshot = await prepare(archive);
  console.log(`Prepared in ${seconds(Date.now() - began)}`);
}

const { sandbox, url, times } = await start(machine.snapshot, 'cube');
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
if (isKnown) await deleteOthers([machine.snapshot, live.snapshot]);
else console.log(`The public page says ${reply.status}, so no snapshot is deleted`);
writeFileSync('prepared.json', JSON.stringify(machine));
writeFileSync('public/machine.json', JSON.stringify(machine));
