// Answers with the address of a new machine, with the example asked for open on it
import { readFileSync } from 'node:fs';
import { minutes, refusal, visitor } from '../limits.js';
import { start } from '../machine.js';

export async function POST(request) {
  try {
    const { snapshot, examples } = JSON.parse(readFileSync(new URL('../prepared.json', import.meta.url), 'utf8'));
    const { example } = await request.json();
    if (!examples.includes(example)) return Response.json({ error: 'There is no such example' }, { status: 404 });
    const who = visitor(request);
    // a preview is for the owner of the project alone
    const refused = process.env.VERCEL_ENV === 'production' && (await refusal(who));
    if (refused) return Response.json({ error: refused }, { status: 429 });
    const { sandbox, url, times } = await start(snapshot, example, who);
    return Response.json({ url, times, minutes, machine: sandbox.name });
  } catch (error) {
    console.error(error);
    // what Vercel says when the plan's hours of this month are used, or too many machines start at once
    const status = error.response?.status;
    if (status === 402) return Response.json({ error: 'The playground is used up for this month. Install Studio to go on' }, { status: 429 });
    if (status === 429) return Response.json({ error: 'The playground is full. Try again in a few minutes' }, { status: 429 });
    return Response.json({ error: 'The machine could not be started. Try again in a moment' }, { status: 502 });
  }
}
