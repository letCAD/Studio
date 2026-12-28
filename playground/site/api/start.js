// Makes a machine for one visitor and answers with its address once the model is there.
// The visitor's Swift code runs on it, so it has no way out to the internet, no secrets, and it's gone after ten minutes
import { Sandbox } from '@vercel/sandbox';

const port = 8787;
const minutes = 10;

export async function POST() {
  const began = Date.now();
  const times = {};
  let sandbox;
  try {
    sandbox = await Sandbox.create({
      image: process.env.PLAYGROUND_IMAGE,
      ports: [port],
      resources: { vcpus: 2 },
      networkPolicy: 'deny-all',
      timeout: minutes * 60_000,
      persistent: false,
    });
    times.machine = Date.now() - began;
    const url = sandbox.domain(port);
    await sandbox.runCommand({
      cmd: '/studio/.build/release/c2c',
      args: ['view', '/play/cube', String(port), '--no-open'],
      env: { STUDIO_HOST: new URL(url).host },
      detached: true,
    });
    await ready(url);
    times.model = Date.now() - began;
    return Response.json({ url, times, minutes });
  } catch (error) {
    console.error(error);
    await sandbox?.stop().catch(() => {});
    return Response.json({ error: 'The machine could not be started', detail: String(error?.message ?? error), times }, { status: 502 });
  }
}

// until the server there shows a model
async function ready(url) {
  let last;
  for (const until = Date.now() + 90_000; Date.now() < until; await new Promise((done) => setTimeout(done, 150))) {
    try {
      const reply = await fetch(`${url}/state`, { signal: AbortSignal.timeout(5000) });
      last = `status ${reply.status}`;
      if (reply.ok && (await reply.json()).report) return;
    } catch (error) {
      last = error.message;
    }
  }
  throw new Error(`Studio didn't answer in 90 seconds, last: ${last}`);
}
