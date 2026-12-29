// How much the playground can be used, so it can't run up a bill, and one visitor can't take all of it. Vercel's list of
// machines is what is counted: it keeps those that stopped for 14 days
import { createHash } from 'node:crypto';
import { Sandbox } from '@vercel/sandbox';

export const minutes = 10; // each machine's time
// 200 minutes of a 4 GB machine a day are 400 GB-hours in 30 days, and Vercel's free plan has 420 a month
export const limits = {
  machines: 8, // at once. Vercel's free plan runs 10, and a deployment needs one
  minutes: 200, // of all visitors, in 24 hours
  visitorMachines: 2, // at once. One stops a moment after its visitor left for another example
  visitorMinutes: 60, // in 24 hours
};
const day = 24 * 60 * 60_000;

// Who asks, as a number that doesn't tell their address. An IPv6 address is of one device, and a home has all that begin the same
export function visitor(request) {
  const address = request.headers.get('x-real-ip') ?? '';
  const home = address.includes(':') && !address.includes('.') ? networkOf(address) : address;
  return createHash('sha256').update(`${process.env.VERCEL_PROJECT_ID} ${home}`).digest('hex').slice(0, 32);
}

function networkOf(address) {
  const [start, end] = address.split('::').map((part) => part.split(':').filter(Boolean));
  const zeros = end ? Array(Math.max(0, 8 - start.length - end.length)).fill('0') : [];
  return [...start, ...zeros, ...(end ?? [])].slice(0, 4).map((part) => parseInt(part, 16).toString(16)).join(':');
}

// why this visitor can't have a machine now, nothing when they can
export async function refusal(who, now = Date.now()) {
  const used = { machines: 0, minutes: 0, visitorMachines: 0, visitorMinutes: 0 };
  // a running one counts whole, as its visitor may stay
  for await (const machine of await Sandbox.list({ sortBy: 'createdAt', sortOrder: 'desc', limit: 50 })) {
    if (machine.createdAt < now - day) break;
    if (!machine.tags?.visitor) continue; // a deployment's own
    const running = ['pending', 'running', 'stopping'].includes(machine.status) && now - machine.createdAt < (minutes + 1) * 60_000;
    const ended = running ? undefined : machine.statusUpdatedAt;
    // Vercel bills a minute at least
    const spent = ended ? Math.min(minutes, Math.max(1, (ended - machine.createdAt) / 60_000)) : minutes;
    used.machines += running;
    used.minutes += spent;
    if (machine.tags.visitor !== who) continue;
    used.visitorMachines += running;
    used.visitorMinutes += spent;
  }
  if (used.visitorMinutes + minutes > limits.visitorMinutes) return 'You have used your time in the playground for today. Come back tomorrow, or install Studio to go on';
  if (used.minutes + minutes > limits.minutes) return 'The playground is used up for today. Come back tomorrow, or install Studio';
  if (used.visitorMachines >= limits.visitorMachines) return 'You have two examples open already. Close one, then try again';
  if (used.machines >= limits.machines) return 'The playground is full. Try again in a few minutes';
}
