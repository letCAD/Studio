// ⌥-click an edge or a face of the model: the rounding or chamfer the caret is in gets the edge rule that takes it,
// written as what the edge is (`.top.and(.circles)`, `.of("hole").at(.top)`), so it still takes it when the sizes
// change. ⇧⌥-click adds edges to the same rule. The program finds the edges at the step that rounds them, before
// the steps after it, and the page shows in orange the edges the rule takes.
import * as THREE from 'three';

// ctx: { camera, renderer, redraw, post, editor, file(), text(file), saved(file), sizes() }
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
    if (text === undefined) return say('Click in your code first: in a .rounded or .chamfered call, or where the rule should go', 'bad');
    const caret = ctx.editor.selectionStart;
    const point = piece.solid.worldToLocal(hit.point.clone()).toArray();
    const call = callAt(text, caret);
    const line = call ? text.slice(0, call.name).split('\n').length : undefined;
    const same = adding && session && session.file === file && session.part === piece.name && session.line === line && (!call || session.call === call.start);
    // the program was made from the saved file: only the rule written here may differ from it
    const saved = ctx.saved(file);
    if (text !== saved && !(same || (session && session.file === file && session.text === text))) {
      return say(`Save ${file} first (⌘S), the model is built from the saved code`, 'bad');
    }
    session = same ? { ...session, points: [...session.points, point] }
      : { file, line, part: piece.name, points: [point], call: call?.start, at: call ? undefined : [caret, ctx.editor.selectionEnd] };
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
    write(answer.rule);
    const what = answer.picked === 'face' ? 'the edges round that face' : answer.picked === 'edges' ? 'those edges' : 'that edge';
    say(`${answer.count} edge${answer.count === 1 ? '' : 's'}: ${answer.rule}${answer.stable ? '' : ' (no rule fits, this one is by position and may miss when sizes change: tag the solid with .tagged("name") for one that follows it)'}. `
      + `Taken for ${what} at ${where}. ⇧⌥-click adds edges, ⌘S saves.`, answer.stable ? 'good' : 'bad');
  }

  // into the call's `edges:`, or at the caret
  function write(rule) {
    const editor = ctx.editor;
    const text = editor.value;
    let from, to, insert = rule;
    const call = session.call !== undefined ? calls(text).find(c => c.start === session.call) : undefined;
    if (call) {
      const edges = call.args.find(a => /^\s*edges\s*:/.test(text.slice(a[0], a[1])));
      if (edges) {
        const value = text.slice(edges[0], edges[1]);
        const colon = value.indexOf(':') + 1;
        [from, to] = [edges[0] + colon, edges[1]];
        insert = ' ' + rule + value.slice(value.trimEnd().length);  // keeps a line break before the parenthesis
      } else if (call.args.length && !/^\s*\[/.test(text.slice(...call.args[0]))) {
        const last = call.args[call.args.length - 1];
        [from, to, insert] = [last[1], last[1], `, edges: ${rule}`];
        const value = text.slice(...last), trimmed = value.trimEnd();
        if (trimmed.length !== value.length) [from, to] = [last[0] + trimmed.length, last[0] + trimmed.length];
      }
    }
    if (from === undefined) [from, to] = session.at ?? [editor.selectionStart, editor.selectionEnd];
    editor.setRangeText(insert, from, to, 'end');
    if (!call) session.at = [from, from + insert.length];
    session.text = editor.value;
    editor.dispatchEvent(new Event('input'));
  }

  return { click, clear, say };
}

// the `.rounded(…)` or `.chamfered(…)` call the caret is in, or on the caret's line: where its name starts, its
// arguments as [from, to] at the top level, and where it ends
export function callAt(text, caret) {
  const found = calls(text);
  const inside = found.filter(c => caret > c.open && caret <= c.close).at(-1);
  if (inside) return inside;
  const lineStart = text.lastIndexOf('\n', caret - 1) + 1, lineEnd = (text.indexOf('\n', caret) + 1 || text.length + 1) - 1;
  return found.find(c => c.start >= lineStart && c.start <= lineEnd) ?? found.find(c => c.start < lineStart && c.close >= lineStart);
}

function calls(text) {
  const out = [];
  for (const m of text.matchAll(/\.(rounded|chamfered)\s*\(/g)) {
    const open = m.index + m[0].length - 1;
    const close = closing(text, open);
    if (close >= 0) out.push({ start: m.index, name: m.index + 1, open, close, args: split(text, open + 1, close) });
  }
  return out;
}

// the parenthesis that closes the one at `open`, past strings and comments
function closing(text, open) {
  let depth = 0;
  for (let i = open; i < text.length; i++) {
    const c = text[i];
    if (c === '"') { i++; while (i < text.length && text[i] !== '"' && text[i] !== '\n') i += text[i] === '\\' ? 2 : 1; }
    else if (c === '/' && text[i + 1] === '/') { while (i < text.length && text[i] !== '\n') i++; }
    else if ('([{'.includes(c)) depth++;
    else if (')]}'.includes(c) && --depth === 0) return i;
  }
  return -1;
}

// the arguments between from and to, split at the commas outside brackets
function split(text, from, to) {
  const args = [];
  let depth = 0, start = from;
  for (let i = from; i < to; i++) {
    const c = text[i];
    if (c === '"') { i++; while (i < to && text[i] !== '"') i += text[i] === '\\' ? 2 : 1; }
    else if ('([{'.includes(c)) depth++;
    else if (')]}'.includes(c)) depth--;
    else if (c === ',' && depth === 0) { args.push([start, i]); start = i + 1; }
  }
  if (text.slice(start, to).trim()) args.push([start, to]);
  return args;
}
