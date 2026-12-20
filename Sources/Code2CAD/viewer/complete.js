// typing in the code pane like in Xcode: completion of Swift and the Shapes DSL, ⌘/ to comment, ⌘[ ⌘] to indent,
// ⌥⌘[ ⌥⌘] to move lines, brackets closed on Enter. Every change goes through insertText, so ⌘Z undoes it.
const codeEditing = (() => {
  const keywords = 'import struct class enum extension protocol func init let var return if else guard for in where while switch case default try throw throws do catch self Self nil true false private public static typealias continue break some any inout mutating'.split(' ');
  const indentUnit = '    ';

  // comments and strings blanked out, so the same positions hold only code
  const strip = text => text
    .replace(/\/\*[\s\S]*?\*\//g, m => m.replace(/[^\n]/g, ' '))
    .replace(/"(?:\\.|[^"\\\n])*"|\/\/[^\n]*/g, m => m[0] === '"' ? '"' + ' '.repeat(m.length - 2) + '"' : ' '.repeat(m.length));

  // splits at the commas that aren't inside brackets
  function splitTop(text) {
    const parts = [];
    let depth = 0, from = 0;
    for (let i = 0; i < text.length; i++) {
      const c = text[i];
      if (c === '-' && text[i + 1] === '>') { i++; continue; }
      if ('([<{'.includes(c)) depth++;
      else if (')]>}'.includes(c)) depth--;
      else if (c === ',' && depth === 0) { parts.push(text.slice(from, i)); from = i + 1; }
    }
    parts.push(text.slice(from));
    return parts.map(p => p.trim()).filter(Boolean);
  }
  function closing(text, open) {
    let depth = 0;
    for (let i = open; i < text.length; i++) {
      if (text[i] === '(') depth++;
      else if (text[i] === ')' && --depth === 0) return i;
    }
    return -1;
  }
  function params(list) {
    return splitTop(list).map(p => {
      p = p.replace(/@\w+(\([^)]*\))?\s*/g, '');
      const colon = p.indexOf(':');
      if (colon < 0) return null;
      const names = p.slice(0, colon).trim().split(/\s+/);
      const rest = p.slice(colon + 1);
      const equal = rest.search(/=(?!=)/);
      const type = (equal < 0 ? rest : rest.slice(0, equal)).trim();
      return { label: names[0], name: names.at(-1), type, optional: equal >= 0, closure: /->/.test(type) && !/^\[/.test(type) };
    }).filter(Boolean);
  }
  // `name(label: ${placeholder}, …)`, a closure last becomes a trailing block
  function call(name, ps) {
    const last = ps.at(-1);
    const block = last?.closure ? ` {\n\t\${${last.name === '_' ? 'content' : last.name}}\n}` : '';
    const args = (block ? ps.slice(0, -1) : ps).map(p => `${p.label === '_' ? '' : p.label + ': '}\${${p.name === '_' ? 'value' : p.name}}`);
    const shown = ps.map(p => `${p.label === '_' ? '' : p.label + ': '}${p.type}`);
    return { insert: block && !args.length ? name + block : `${name}(${args.join(', ')})${block}`, shown: `${name}(${shown.join(', ')})` };
  }

  // the public names of the Shapes library, from its sources
  function parseShapes(files) {
    const globals = [], members = [];
    const add = (list, name, kind, insert = name, shown = name, detail = '') => list.push({ name, kind, insert, shown, detail });
    const variants = (list, owner, name, kind, ps, detail) => {
      const full = call(name, ps);
      const required = ps.filter(p => !p.optional);
      add(list, owner ?? name, kind, full.insert, full.shown, detail);
      if (required.length < ps.length && required.length) { const short = call(name, required); add(list, owner ?? name, kind, short.insert, short.shown, detail); }
    };
    for (const { text } of files) {
      const clean = strip(text);
      const stack = [];
      let pending = null;
      const scan = /[{}]|\b(public\s+)?(?:(?:final|indirect)\s+)?(struct|enum|protocol|extension|class)\s+([A-Za-z_][\w.]*)|\bpublic\s+(static\s+)?func\s+([A-Za-z_]\w*)\s*(?:<[^>]*>)?\s*\(|\bpublic\s+init\s*\(|\bpublic\s+(static\s+)?(?:var|let)\s+([A-Za-z_][\w\s,]*?)\s*[:=]|^[ \t]*case\s+([^\n=:{}]+)/gm;
      for (const m of clean.matchAll(scan)) {
        const top = stack.at(-1);
        const owner = top && top.type ? top : null;
        if (m[0] === '{') { stack.push(pending ?? {}); pending = null; continue; }
        if (m[0] === '}') { stack.pop(); continue; }
        if (m[2]) {
          pending = { type: m[2], name: m[3], public: !!m[1] || m[2] === 'extension' };
          if (m[1] && !owner && m[2] !== 'extension') add(globals, m[3], m[2] === 'protocol' ? 'protocol' : m[2]);
          continue;
        }
        const open = m.index + m[0].length - 1;
        if (m[5]) {
          pending = {};
          if (!owner || m[5].startsWith('build')) continue;
          const end = closing(clean, open);
          variants(members, null, m[5], m[4] ? 'static' : 'method', params(clean.slice(open + 1, end)), owner.name);
        } else if (m[0].startsWith('public') && /\binit\s*\($/.test(m[0])) {
          pending = {};
          if (!owner || owner.type === 'protocol' || owner.type === 'extension' && !/^[A-Z]/.test(owner.name)) continue;
          const end = closing(clean, open);
          const ps = params(clean.slice(open + 1, end));
          if (!ps.length || ps.some(p => p.label.endsWith('Literal'))) continue;
          variants(globals, owner.name, owner.name, 'init', ps, '');
        } else if (m[7]) {
          if (owner) for (const name of m[7].split(',').map(n => n.trim()).filter(n => n && n !== 'description')) add(members, name, m[6] ? 'static' : 'property', name, name, owner.name);
        } else if (m[8] && owner?.type === 'enum' && owner.public) {
          for (const item of splitTop(m[8])) {
            const [, name, assoc] = item.match(/^([A-Za-z_]\w*)\s*(?:\((.*)\))?/) ?? [];
            if (!name) continue;
            if (assoc === undefined) add(members, name, 'case', name, name, owner.name);
            else {
              const ps = splitTop(assoc).map((a, i) => { const [l, t] = a.includes(':') ? a.split(':').map(s => s.trim()) : ['_', a.trim()]; return { label: l, name: l === '_' ? `value${i ? i + 1 : ''}` : l, type: t }; });
              const c = call(name, ps);
              add(members, name, 'case', c.insert, c.shown, owner.name);
            }
          }
        }
      }
    }
    return { globals, members };
  }

  function attach(t, { symbols, texts }) {
    let marks = []; // placeholders left to fill: [start, end]
    let before = null; // the selection and length before an input
    let list = null, entries = [], chosen = 0, from = 0;

    const lineStart = at => t.value.lastIndexOf('\n', at - 1) + 1;
    const lineEnd = at => { const i = t.value.indexOf('\n', at); return i < 0 ? t.value.length : i; };
    const replace = (start, end, text) => {
      marks = [];
      t.setSelectionRange(start, end);
      if (text) document.execCommand('insertText', false, text);
      else if (start !== end) document.execCommand('delete');
    };
    // the whole lines of the selection
    const selectedLines = () => {
      const s = t.selectionStart, e = t.selectionEnd;
      const start = lineStart(s);
      const end = lineEnd(e > s && t.value[e - 1] === '\n' ? e - 1 : e);
      return { start, end, lines: t.value.slice(start, end).split('\n') };
    };
    const changeLines = (change, keepCaret) => {
      const s = t.selectionStart, e = t.selectionEnd;
      const { start, end, lines } = selectedLines();
      const next = change(lines);
      const text = next.join('\n');
      if (text === lines.join('\n')) return;
      replace(start, end, text);
      if (s === e && keepCaret) {
        const moved = next[0].length - lines[0].length;
        const caret = Math.max(start, s + moved);
        t.setSelectionRange(caret, caret);
      } else t.setSelectionRange(start, start + text.length);
    };

    function toggleComment() {
      changeLines(lines => {
        const used = lines.filter(l => l.trim());
        const commented = used.length && used.every(l => /^\s*\/\//.test(l));
        if (commented) return lines.map(l => l.replace(/^(\s*)\/\/ ?/, '$1'));
        const indent = used.length ? Math.min(...used.map(l => l.match(/^ */)[0].length)) : 0;
        return lines.map(l => !l.trim() && used.length ? l : l.slice(0, indent) + '// ' + l.slice(indent));
      }, true);
    }
    const indent = more => changeLines(lines => lines.map(l => more ? (l.trim() ? indentUnit + l : l) : l.replace(new RegExp(`^ {1,${indentUnit.length}}`), '')), true);
    function moveLines(up) {
      const s = t.selectionStart, e = t.selectionEnd;
      const { start, end } = selectedLines();
      const v = t.value;
      if (up ? start === 0 : end === v.length) return;
      const block = v.slice(start, end);
      if (up) {
        const prev = lineStart(start - 1);
        replace(prev, end, block + '\n' + v.slice(prev, start - 1));
        const shift = start - prev;
        t.setSelectionRange(s - shift, e - shift);
      } else {
        const next = lineEnd(end + 1);
        const below = v.slice(end + 1, next);
        replace(start, next, below + '\n' + block);
        t.setSelectionRange(s + below.length + 1, e + below.length + 1);
      }
    }
    function newline() {
      const s = t.selectionStart, v = t.value;
      const line = v.slice(lineStart(s), s);
      const after = v.slice(s, lineEnd(s));
      const pad = line.match(/^\s*/)[0];
      const opens = /[{(\[]\s*$/.test(line);
      const clean = strip(v);
      const unclosed = (clean.match(/{/g) ?? []).length > (clean.match(/}/g) ?? []).length;
      if (opens && /^\s*[})\]]/.test(after)) {
        replace(s, s + after.match(/^\s*/)[0].length, `\n${pad}${indentUnit}\n${pad}`);
      } else if (/{\s*$/.test(line) && unclosed && !after.trim()) {
        replace(s, t.selectionEnd, `\n${pad}${indentUnit}\n${pad}}`);
        const caret = s + 1 + pad.length + indentUnit.length;
        return t.setSelectionRange(caret, caret);
      } else return replace(s, t.selectionEnd, '\n' + pad + (opens ? indentUnit : ''));
      const caret = s + 1 + pad.length + indentUnit.length;
      t.setSelectionRange(caret, caret);
    }

    // ---- placeholders, `${name}` in a completion: Tab goes to the next one
    function insertTemplate(start, end, template) {
      const pad = t.value.slice(lineStart(start), start).match(/^\s*/)[0];
      let text = '', found = [];
      template.replace(/\n/g, '\n' + pad).replace(/\t/g, indentUnit).split(/(\$\{[^}]*\})/).forEach(part => {
        if (part.startsWith('${')) { found.push([start + text.length, start + text.length + part.length - 3]); text += part.slice(2, -1); }
        else text += part;
      });
      replace(start, end, text);
      marks = found;
      if (marks.length) nextMark(); else t.setSelectionRange(start + text.length, start + text.length);
    }
    function nextMark(back) {
      if (!marks.length) return false;
      const at = t.selectionStart;
      const pick = back ? [...marks].reverse().find(m => m[0] < at) ?? marks.at(-1) : marks.find(m => m[0] > at || (m[0] === at && t.selectionEnd !== m[1])) ?? marks[0];
      t.setSelectionRange(...pick);
      return true;
    }
    t.addEventListener('beforeinput', () => { before = [t.selectionStart, t.selectionEnd, t.value.length]; });
    t.addEventListener('input', e => {
      if (e.inputType === 'historyUndo' || e.inputType === 'historyRedo') marks = [];
      if (before && marks.length) {
        const [s, end, length] = before, delta = t.value.length - length;
        marks = marks.flatMap(m => m[1] <= s ? [m] : m[0] >= end ? [[m[0] + delta, m[1] + delta]] : []);
      }
      before = null;
      if (accepting) return;
      if (e.inputType === 'insertText' && e.data && /[\w.]$/.test(e.data)) open(false);
      else if (e.inputType?.startsWith('delete') && list) open(true);
      else close();
    });

    // ---- completion list
    let accepting = false;
    const listEl = Object.assign(document.createElement('ul'), { id: 'completions', role: 'listbox', hidden: true });
    listEl.setAttribute('aria-label', 'Completions');
    listEl.addEventListener('pointerdown', e => e.preventDefault());  // keeps the caret in the code
    listEl.addEventListener('click', e => { const li = e.target.closest('li'); if (li) { chosen = Number(li.dataset.i); accept(); } });
    document.body.append(listEl);
    const badge = { struct: 'S', class: 'C', enum: 'E', protocol: 'P', init: 'S', method: 'M', static: 'M', property: 'V', case: 'E', keyword: 'K', word: 'T' };

    function candidates(member) {
      const { globals, members } = symbols();
      const words = new Map();
      for (const text of texts()) for (const w of strip(text).match(/\b[A-Za-z_]\w+\b/g) ?? []) if (!keywords.includes(w)) words.set(w, (words.get(w) ?? 0) + 1);
      const own = [...words.keys()].map(w => ({ name: w, kind: 'word', insert: w, shown: w, detail: '', count: words.get(w) }));
      return member ? [...members, ...own] : [...globals, ...keywords.map(k => ({ name: k, kind: 'keyword', insert: k, shown: k, detail: '' })), ...own];
    }
    function score(name, typed) {
      if (!typed) return 1;
      if (name.startsWith(typed)) return 0;
      if (name.toLowerCase().startsWith(typed.toLowerCase())) return 1;
      if (name[0].toLowerCase() !== typed[0].toLowerCase()) return -1;
      let i = 0;
      for (const c of name.toLowerCase()) if (c === typed[i]?.toLowerCase()) i++;
      return i === typed.length ? 3 : -1;
    }
    // after `around: .` or `mirrored(.`, the types that fit there, from the library's signatures
    function expectedTypes(head) {
      const types = new Set();
      const { globals, members } = symbols();
      const label = head.match(/(\w+):\s*\.\s*$/)?.[1];
      const call = head.match(/(\w+)\(\s*\.\s*$/)?.[1];
      const named = label && new RegExp(`[(,] ?${label}: \\[?(\\w+)`, 'g');
      for (const c of [...globals, ...members]) {
        if (named) for (const m of c.shown.matchAll(named)) types.add(m[1]);
        if (call && c.shown.startsWith(call + '(')) { const t = c.shown.slice(call.length + 1).match(/^\[?(\w+)[\],)?]/)?.[1]; if (t) types.add(t); }
      }
      return types;
    }
    function open(refresh) {
      const s = t.selectionStart;
      if (s !== t.selectionEnd) return close();
      const v = t.value;
      const line = v.slice(lineStart(s), s);
      const cleaned = strip(line);
      if ((line && cleaned.at(-1) !== line.at(-1)) || (cleaned.match(/"/g) ?? []).length % 2) return close();  // in a comment or a string
      const typed = line.match(/[A-Za-z_]\w*$/)?.[0] ?? '';
      const head = line.slice(0, line.length - typed.length);
      const member = /\.\s*$/.test(head) && !/(^|[^\w$])\d+\.$/.test(head);
      if (!typed && !member) return close();
      if (/^\d/.test(typed)) return close();
      from = s - typed.length;
      const expected = member ? expectedTypes(head) : new Set();
      const seen = new Set();
      const kinds = ['init', 'struct', 'enum', 'class', 'protocol', 'case', 'static', 'property', 'method', 'keyword', 'word'];
      entries = candidates(member)
        .filter(c => !(c.kind === 'word' && c.name === typed && c.count < 2))
        .map(c => ({ ...c, rank: score(c.name, typed) }))
        .filter(c => c.rank >= 0)
        .sort((a, b) => expected.has(b.detail) - expected.has(a.detail) || a.rank - b.rank || kinds.indexOf(a.kind) - kinds.indexOf(b.kind) || a.name.length - b.name.length || a.shown.localeCompare(b.shown))
        .filter(c => !seen.has(c.insert) && seen.add(c.insert))
        .slice(0, 60);
      if (!entries.length || (entries.length === 1 && entries[0].insert === typed)) return close();
      if (!refresh || !list) chosen = 0;
      chosen = Math.min(chosen, entries.length - 1);
      list = true;
      draw();
    }
    function draw() {
      listEl.replaceChildren(...entries.map((c, i) => {
        const li = document.createElement('li');
        li.dataset.i = i;
        li.setAttribute('role', 'option');
        li.setAttribute('aria-selected', i === chosen);
        const b = Object.assign(document.createElement('b'), { textContent: badge[c.kind] ?? '·', className: c.kind });
        const span = Object.assign(document.createElement('span'), { textContent: c.shown });
        const small = Object.assign(document.createElement('small'), { textContent: c.detail });
        li.append(b, span, small);
        return li;
      }));
      listEl.hidden = false;
      place();
      listEl.children[chosen]?.scrollIntoView({ block: 'nearest' });
    }
    let charWidth;
    function place() {
      if (!charWidth) {
        const probe = Object.assign(document.createElement('span'), { textContent: 'M'.repeat(40) });
        probe.style.cssText = 'position:absolute;visibility:hidden;white-space:pre;font:inherit';
        t.parentNode.append(probe);
        charWidth = probe.getBoundingClientRect().width / 40;
        probe.remove();
      }
      const rows = t.value.split('\n').length;
      const box = t.getBoundingClientRect();
      const lineHeight = box.height / rows;
      const lines = t.value.slice(0, from).split('\n');
      const x = box.left + lines.at(-1).length * charWidth - 26;
      const y = box.top + lines.length * lineHeight;
      const height = listEl.offsetHeight;
      listEl.style.left = `${Math.max(8, Math.min(x, innerWidth - listEl.offsetWidth - 8))}px`;
      listEl.style.top = `${y + height + 8 > innerHeight ? y - lineHeight - height - 2 : y + 2}px`;
    }
    function close() {
      list = null;
      listEl.hidden = true;
    }
    function accept() {
      const c = entries[chosen];
      close();
      if (!c) return;
      accepting = true;
      insertTemplate(from, t.selectionEnd, c.insert);
      accepting = false;
    }
    t.addEventListener('blur', close);
    t.addEventListener('click', close);
    addEventListener('scroll', () => list && place(), true);

    t.addEventListener('keydown', e => {
      const cmd = e.metaKey || e.ctrlKey;
      if (list) {
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
          e.preventDefault();
          chosen = (chosen + (e.key === 'ArrowDown' ? 1 : -1) + entries.length) % entries.length;
          return draw();
        }
        const done = entries[chosen]?.insert === t.value.slice(from, t.selectionStart);  // already typed: Enter is a new line
        if (e.key === 'Enter' && done) close();
        else if ((e.key === 'Enter' || e.key === 'Tab') && !cmd && !e.shiftKey) { e.preventDefault(); return accept(); }
        if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); return close(); }
        if (['ArrowLeft', 'ArrowRight', 'Home', 'End', 'PageUp', 'PageDown'].includes(e.key) || cmd) close();
      }
      if (e.key === 'Escape' && !cmd) { e.preventDefault(); e.stopPropagation(); marks = []; return open(false); }  // like Xcode
      if (e.key === ' ' && e.ctrlKey) { e.preventDefault(); return open(false); }
      if (cmd && !e.altKey && (e.key === '/' || e.code === 'Slash')) { e.preventDefault(); return toggleComment(); }
      if (cmd && (e.key === ']' || e.key === '[' || e.code === 'BracketRight' || e.code === 'BracketLeft')) {
        e.preventDefault();
        const right = e.key === ']' || e.code === 'BracketRight';
        return e.altKey ? moveLines(!right) : indent(right);
      }
      if (e.key === 'Tab' && !cmd && !e.altKey) {
        e.preventDefault();
        if (nextMark(e.shiftKey)) return;
        const multi = t.value.slice(t.selectionStart, t.selectionEnd).includes('\n');
        if (e.shiftKey || multi) return indent(!e.shiftKey);
        return replace(t.selectionStart, t.selectionEnd, indentUnit);
      }
      if (e.key === 'Enter' && !cmd && !e.altKey && !e.shiftKey) { e.preventDefault(); marks = []; return newline(); }
      if (e.key === '}' && !cmd && t.selectionStart === t.selectionEnd) {
        const s = t.selectionStart, line = t.value.slice(lineStart(s), s);
        if (/^ +$/.test(line) && line.length >= indentUnit.length) { e.preventDefault(); replace(s - indentUnit.length, s, '}'); }
      }
    });
    return { reset() { marks = []; close(); } };
  }

  return { attach, parseShapes };
})();
