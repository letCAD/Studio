// The visitors' machines on Vercel Sandbox: a snapshot with Studio and the examples, and one started from it
import { Sandbox, Snapshot } from '@vercel/sandbox';
import { minutes } from './limits.js';

const port = 8787;
// The machine is for arm64, which a Mac makes without emulating. Vercel has that in this region only
const region = 'iad1';

// Unpacks what `make playground` made of the image on a plain machine, and answers with the snapshot of it
export async function prepare(archive) {
  const sandbox = await Sandbox.create({
    image: 'vcr.vercel.com/vercel/sandbox/ubuntu:latest',
    architecture: 'arm64',
    region,
    resources: { vcpus: 2 },
    timeout: 20 * 60_000,
    persistent: false,
  });
  try {
    const unpacked = await sandbox.runCommand({
      cmd: 'bash',
      args: ['-euo', 'pipefail', '-c', 'command -v curl >/dev/null || { apt-get update; apt-get install -y curl ca-certificates; }; mkdir /machine; curl -fsSL "$1" | tar xz -C /machine; sync', '-', archive],
      sudo: true,
    });
    if (unpacked.exitCode !== 0) throw new Error(`It could not be unpacked: ${await unpacked.stderr()}`);
    return (await sandbox.snapshot({ expiration: 0 })).snapshotId;
  } catch (error) {
    await sandbox.stop().catch(() => {});
    throw error;
  }
}

// each is about 2 GB
export async function deleteOthers(kept) {
  for await (const { id, status } of await Snapshot.list()) {
    if (!kept.includes(id) && status !== 'deleted') await (await Snapshot.get({ snapshotId: id })).delete();
  }
}

// A machine for one visitor with an example open, once the model is there. Their Swift code runs on it, so it has no way
// out to the internet, no secrets, and it's gone after ten minutes. visitor: who it is counted for, see limits.js
export async function start(snapshotId, example, visitor) {
  const began = Date.now();
  const sandbox = await Sandbox.create({
    source: { type: 'snapshot', snapshotId },
    region,
    ports: [port],
    resources: { vcpus: 2 },
    networkPolicy: 'deny-all',
    timeout: minutes * 60_000,
    persistent: false,
    tags: visitor ? { visitor } : undefined,
  });
  try {
    const times = { machine: Date.now() - began };
    const url = sandbox.domain(port);
    await sandbox.runCommand({ cmd: '/machine/start.sh', args: [new URL(url).host, example], sudo: true, detached: true });
    await until(url, (state) => state.report);
    times.model = Date.now() - began;
    return { sandbox, url, times };
  } catch (error) {
    await sandbox.stop().catch(() => {});
    throw error;
  }
}

// when the visitor leaves before its time is over
export async function stop(name) {
  await (await Sandbox.get({ name })).stop();
}

// what Studio there says, once it is as wanted
export async function until(url, wanted) {
  let last;
  for (const end = Date.now() + 90_000; Date.now() < end; await new Promise((done) => setTimeout(done, 150))) {
    try {
      const reply = await fetch(`${url}/state`, { signal: AbortSignal.timeout(5000) });
      last = `status ${reply.status}`;
      if (!reply.ok) continue;
      const state = await reply.json();
      if (wanted(state)) return state;
      last = state.error ?? state.building ?? 'another model';
    } catch (error) {
      last = error.message;
    }
  }
  throw new Error(`Studio wasn't ready in 90 seconds, last: ${last}`);
}
