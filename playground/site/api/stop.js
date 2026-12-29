// The visitor left: their machine stops now, not after its ten minutes. Its name is random, and only its visitor has it
import { stop } from '../machine.js';

export async function POST(request) {
  try {
    await stop(await request.text());
  } catch (error) {
    console.error(error);  // it stops by itself later
  }
  return new Response(null, { status: 204 });
}
