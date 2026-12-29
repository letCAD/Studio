// The button: answers with the address of a new machine
import { readFileSync } from 'node:fs';
import { minutes, start } from '../machine.js';

export async function POST() {
  try {
    const { snapshot } = JSON.parse(readFileSync(new URL('../prepared.json', import.meta.url), 'utf8'));
    if (!snapshot) return Response.json({ error: 'The playground is not open yet' }, { status: 403 });
    const { url, times } = await start(snapshot);
    return Response.json({ url, times, minutes });
  } catch (error) {
    console.error(error);
    return Response.json({ error: `The machine could not be started: ${error.message}` }, { status: 502 });
  }
}
