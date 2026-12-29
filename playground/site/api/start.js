// Answers with the address of a new machine, with the example asked for open on it
import { readFileSync } from 'node:fs';
import { minutes, start } from '../machine.js';

export async function POST(request) {
  try {
    const { snapshot, examples } = JSON.parse(readFileSync(new URL('../prepared.json', import.meta.url), 'utf8'));
    if (!snapshot) return Response.json({ error: 'The playground is not open yet' }, { status: 403 });
    const { example } = await request.json();
    if (!examples.includes(example)) return Response.json({ error: 'There is no such example' }, { status: 404 });
    const { sandbox, url, times } = await start(snapshot, example);
    return Response.json({ url, times, minutes, machine: sandbox.name });
  } catch (error) {
    console.error(error);
    return Response.json({ error: `The machine could not be started: ${error.message}` }, { status: 502 });
  }
}
