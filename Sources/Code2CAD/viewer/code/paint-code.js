// The colours of the code
import { page } from '../page.js';
import { escape, post } from '../helpers.js';
import { drawCode } from './code-pane.js';
import { paintTyped, unsavedFiles } from './editor.js';
import { otherFiles } from '../model/files.js';

// Xcode's colours: what each name is comes from the server (Code2CADCore's SwiftColors), as the Mac app works it out.
// It answers in a few ms; until then the lines that didn't change keep their spans, and a changed one is read here,
// with the kinds its words had
let colored = { file: undefined, text: undefined, rows: [], lines: new Map(), words: new Map() };
let coloring = false;
const rough = /(\/\/.*$)|("(?:\\.|[^"\\])*"?)|(?<![$.\w])(\d+(?:\.\d+)?)(?![\w]|\.\d)|([A-Za-z_]\w*)/g; // not $0.1 or pair.0
function roughSpans(line) {
  return [...line.matchAll(rough)].flatMap(m => {
    const kind = m[1] ? 'comment' : m[2] ? 'string' : m[3] ? 'number' : colored.words.get(m[4]);
    return kind ? [{ at: m.index, length: m[0].length, kind }] : [];
  });
}

// [line, its spans from its start] of each line; a comment or a string over several lines is one in each
function byLine(text, spans) {
  /** @type {[string, any[]][]} */
  const rows = [];
  let start = 0,
    next = 0;
  for (const line of text.split('\n')) {
    const end = start + line.length,
      mine = [];
    while (next < spans.length && spans[next].at < end) {
      const { at, length, kind } = spans[next];
      const from = Math.max(at, start),
        to = Math.min(at + length, end);
      if (to > from) mine.push({ at: from - start, length: to - from, kind });
      if (at + length > end) break; // goes on in the next line
      next++;
    }
    rows.push([line, mine]);
    start = end + 1;
  }
  return rows;
}

// asks for the shown code's colours when they aren't known yet, one question at a time, and paints it again with them
export async function colorCode() {
  /** @returns {[string, string]} */
  const now = () => [
    page.shownFile,
    unsavedFiles.get(page.shownFile)?.text ?? page.code.get(page.shownFile) ?? otherFiles.get(page.shownFile)?.text,
  ];
  const known = ([file, text]) => text === undefined || (colored.file === file && colored.text === text);
  if (coloring) return;
  coloring = true;
  try {
    for (let asked = now(); !known(asked); asked = now()) {
      const [file, text] = asked;
      const reply = await post('/colors', { file, text });
      if (!reply.ok) break;
      const spans = await reply.json();
      const words = new Map(
        spans
          .filter(s => !['string', 'comment', 'number'].includes(s.kind))
          .map(s => [text.slice(s.at, s.at + s.length), s.kind]),
      );
      const rows = byLine(text, spans);
      colored = { file, text, rows, lines: new Map(rows), words };
      if (!known(now())) continue;
      if (unsavedFiles.has(file)) paintTyped();
      else drawCode();
    }
  } catch {} // the builder isn't running, the page says so
  coloring = false;
}

// row: its place in the file; a line that moved is found by its text
export function paintLine(line, row) {
  let html = '',
    at = 0;
  const [known, spans] = colored.rows[row] ?? [];
  for (const span of known === line ? spans : (colored.lines.get(line) ?? roughSpans(line))) {
    const text = line.slice(span.at, span.at + span.length);
    html += escape(line.slice(at, span.at));
    at = span.at + span.length;
    if (span.kind === 'string' && /^"#[0-9A-Fa-f]{6}"$/.test(text)) {
      // a colour: its opening quote is drawn as a swatch, same width, click to pick
      html += `<q class="color" data-column="${span.at + 1}" data-value="${text.slice(1, -1)}"><b style="background:${text.slice(1, -1)}">"</b>${text.slice(1)}</q>`;
    } else if (span.kind === 'number' && /^\d+(\.\d+)?$/.test(text)) {
      // click to change it
      html += `<var data-column="${span.at}">${text}</var>`;
    } else {
      const tag = { comment: 'i', string: 'q', keyword: 'b' }[span.kind];
      // a switch that isn't written into the file yet is shown in its place, see showTrials
      html +=
        text === 'true' || text === 'false'
          ? `<b data-column="${span.at}">${text}</b>`
          : tag
            ? `<${tag}>${escape(text)}</${tag}>`
            : `<span class="${span.kind}">${escape(text)}</span>`;
    }
  }
  return html + escape(line.slice(at)) || ' ';
}
