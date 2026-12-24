// ⌥-click an edge or a face of the model: the rounding or chamfer the caret is in gets the edge rule that takes it,
// written as what the edge is (`.top.and(.circles)`, `.of("hole").at(.top)`), so it still takes it when the sizes
// change. ⇧⌥-click adds edges to the same rule. The program finds the edges at the step that rounds them, before
// the steps after it, and the page shows in orange the edges the rule takes.
import * as THREE from 'three';

// ctx: { camera, renderer, redraw, post, editor, file(), text(file), saved(file), sizes() }
// Which call the caret is in and where the rule goes are worked out by the server, as the Mac app does
export function picking(ctx) {
  const note = Object.assign(document.createElement('div'), { id: 'pick-note', role: 'status', hidden: true });
  ctx.renderer.domElement.parentElement.append(note);
  let session; // { file, line, part, points, call: the call's start in the text, or at: [from, to] of the rule written at the caret }
  let shown = []; // [piece root, line] drawn for the last answer
  let asking = 0;

  function say(text, kind = '') {
    note.hidden = !text;
    note.className = kind;
    note.textContent = text;
  }

  function clear() {
    for (const [root, line] of shown) { root.remove(line); line.geometry.dispose(); line.material.dispose(); }
    shown = [];
    ctx.redraw();
  }

  function draw(piece, edges) {
    clear();
    const material = new THREE.LineBasicMaterial({ color: 0xf97316, depthTest: false, transparent: true });
    for (const points of edges) {
      const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints(points.map(p => new THREE.Vector3(...p))), material.clone());
      line.renderOrder = 200;
      piece.root.add(line);
      shown.push([piece.root, line]);
    }
    material.dispose();
    ctx.redraw();
  }

  // how far from an edge a click still means it: a few pixels at the click
  function reach(point) {
    const height = ctx.renderer.domElement.clientHeight || 1;
    const away = ctx.camera.position.distanceTo(point);
    return Math.max(0.05, 7 * 2 * away * Math.tan(THREE.MathUtils.degToRad(ctx.camera.fov / 2)) / height);
  }

  async function click(piece, hit, adding) {
    const file = ctx.file();
    const text = ctx.text(file);
    if (text === undefined) return say('Click in your code first: in a .fillet or .chamfer call, or where the rule should go', 'bad');
    const caret = ctx.editor.selectionStart, end = ctx.editor.selectionEnd;
    const point = piece.solid.worldToLocal(hit.point.clone()).toArray();
    // the call the caret is in, found by the server (Code2CADCore's EdgeRules)
    const call = await ask('/rule/call', { text, caret });
    if (call === undefined) return say("The builder isn't running", 'bad');
    const line = call?.line;
    const same = adding && session && session.file === file && session.part === piece.name && session.line === line && (!call || session.call === call.start);
    // the program was made from the saved file: only the rule written here may differ from it
    const saved = ctx.saved(file);
    if (text !== saved && !(same || (session && session.file === file && session.text === text))) {
      return say(`Save ${file} first (⌘S), the model is built from the saved code`, 'bad');
    }
    session = same ? { ...session, points: [...session.points, point] }
      : { file, line, part: piece.name, points: [point], call: call?.start, at: call ? undefined : [caret, end] };
    const turn = ++asking;
    say(`Finding the edge${session.points.length > 1 ? 's' : ''}…`);
    const where = call ? `${file}, line ${line}` : `the ${piece.name.replaceAll('_', ' ')} part`;
    const reply = await ctx.post('/pick', {
      values: ctx.sizes(),
      pick: { file: call ? file : undefined, line, part: piece.name, points: session.points, reach: reach(hit.point) },
    }).catch(() => undefined);
    if (turn !== asking) return;
    if (!reply?.ok) return say(!reply ? "The builder isn't running" : reply.status === 409 ? 'Wait for the code to compile, then click again' : `Could not find the edges at ${where}`, 'bad');
    const answer = await reply.json();
    if (answer.error) return say(answer.error, 'bad');
    draw(piece, answer.edges);
    if (!(await write(answer.rule)) || turn !== asking) return;
    const what = answer.picked === 'face' ? 'the edges round that face' : answer.picked === 'edges' ? 'those edges' : 'that edge';
    say(`${answer.count} edge${answer.count === 1 ? '' : 's'}: ${answer.rule}${answer.stable ? '' : ' (no rule fits, this one is by position and may miss when sizes change: tag the solid with .tagged("name") for one that follows it)'}. `
      + `Taken for ${what} at ${where}. ⇧⌥-click adds edges, ⌘S saves.`, answer.stable ? 'good' : 'bad');
  }

  // a JSON answer from the server, null for none, undefined when it can't be reached
  async function ask(path, body) {
    const reply = await ctx.post(path, body).catch(() => undefined);
    return reply?.ok ? reply.json() : undefined;
  }

  // into the call's `edges:`, or at the caret: where, the server works out (Code2CADCore's EdgeRules)
  async function write(rule) {
    const editor = ctx.editor;
    const edit = await ask('/rule/edit', { text: editor.value, rule, call: session.call ?? null, selection: session.at ?? [editor.selectionStart, editor.selectionEnd] });
    if (!edit) { say("The builder isn't running", 'bad'); return false; }
    editor.setRangeText(edit.insert, edit.from, edit.to, 'end');
    if (!edit.inCall) session.at = [edit.from, edit.from + edit.insert.length];
    session.text = editor.value;
    editor.dispatchEvent(new Event('input'));
    return true;
  }

  return { click, clear, say, said: () => note.textContent };
}
