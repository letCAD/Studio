// typing in the code pane like in Xcode: completion of Swift and the LetCAD DSL (what fits comes from the server,
// Code2CADCore's Completion, as in the Mac app), ⌘/ to comment, ⌘[ ⌘] to indent,
// ⌥⌘[ ⌥⌘] to move lines, brackets closed on Enter. Every change goes through insertText, so ⌘Z undoes it.
const codeEditing = (() => {
  const indentUnit = '    ';

  // comments and strings blanked out, so the same positions hold only code
  const strip = text =>
    text
      .replace(/\/\*[\s\S]*?\*\//g, m => m.replace(/[^\n]/g, ' '))
      .replace(/"(?:\\.|[^"\\\n])*"|\/\/[^\n]*/g, m =>
        m[0] === '"' ? '"' + ' '.repeat(m.length - 2) + '"' : ' '.repeat(m.length),
      );

  // complete(text, caret): what fits at the caret, from the server ({ from, entries } or null)
  function attach(t, { complete }) {
    let marks = []; // placeholders left to fill: [start, end]
    let before = null; // the selection and length before an input
    let list = null,
      entries = [],
      chosen = 0,
      from = 0;

    const lineStart = at => t.value.lastIndexOf('\n', at - 1) + 1;
    const lineEnd = at => {
      const i = t.value.indexOf('\n', at);
      return i < 0 ? t.value.length : i;
    };
    const replace = (start, end, text) => {
      marks = [];
      t.setSelectionRange(start, end);
      if (text) document.execCommand('insertText', false, text);
      else if (start !== end) document.execCommand('delete');
    };
    // the whole lines of the selection
    const selectedLines = () => {
      const s = t.selectionStart,
        e = t.selectionEnd;
      const start = lineStart(s);
      const end = lineEnd(e > s && t.value[e - 1] === '\n' ? e - 1 : e);
      return { start, end, lines: t.value.slice(start, end).split('\n') };
    };
    const changeLines = (change, keepCaret) => {
      const s = t.selectionStart,
        e = t.selectionEnd;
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
        return lines.map(l => (!l.trim() && used.length ? l : l.slice(0, indent) + '// ' + l.slice(indent)));
      }, true);
    }
    const indent = more =>
      changeLines(
        lines =>
          lines.map(l =>
            more ? (l.trim() ? indentUnit + l : l) : l.replace(new RegExp(`^ {1,${indentUnit.length}}`), ''),
          ),
        true,
      );
    function moveLines(up) {
      const s = t.selectionStart,
        e = t.selectionEnd;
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
      const s = t.selectionStart,
        v = t.value;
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
      let text = '',
        found = [];
      template
        .replace(/\n/g, '\n' + pad)
        .replace(/\t/g, indentUnit)
        .split(/(\$\{[^}]*\})/)
        .forEach(part => {
          if (part.startsWith('${')) {
            found.push([start + text.length, start + text.length + part.length - 3]);
            text += part.slice(2, -1);
          } else text += part;
        });
      replace(start, end, text);
      marks = found;
      if (marks.length) nextMark();
      else t.setSelectionRange(start + text.length, start + text.length);
    }
    function nextMark(back) {
      if (!marks.length) return false;
      const at = t.selectionStart;
      const pick = back
        ? ([...marks].reverse().find(m => m[0] < at) ?? marks.at(-1))
        : (marks.find(m => m[0] > at || (m[0] === at && t.selectionEnd !== m[1])) ?? marks[0]);
      t.setSelectionRange(...pick);
      return true;
    }
    t.addEventListener('beforeinput', () => {
      before = [t.selectionStart, t.selectionEnd, t.value.length];
    });
    t.addEventListener('input', e => {
      if (e.inputType === 'historyUndo' || e.inputType === 'historyRedo') marks = [];
      if (before && marks.length) {
        const [s, end, length] = before,
          delta = t.value.length - length;
        marks = marks.flatMap(m => (m[1] <= s ? [m] : m[0] >= end ? [[m[0] + delta, m[1] + delta]] : []));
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
    listEl.addEventListener('pointerdown', e => e.preventDefault()); // keeps the caret in the code
    listEl.addEventListener('click', e => {
      const li = e.target.closest('li');
      if (li) {
        chosen = Number(li.dataset.i);
        accept();
      }
    });
    document.body.append(listEl);
    const badge = {
      struct: 'S',
      class: 'C',
      enum: 'E',
      protocol: 'P',
      init: 'S',
      method: 'M',
      static: 'M',
      property: 'V',
      case: 'E',
      keyword: 'K',
      word: 'T',
    };

    let asked = 0; // completions asked for: only the last answer is shown
    async function open(refresh) {
      const s = t.selectionStart;
      if (s !== t.selectionEnd) return close();
      const turn = ++asked;
      const answer = await complete(t.value, s).catch(() => null);
      if (turn !== asked || t.selectionStart !== s || t.selectionEnd !== s) return;
      if (!answer) return close();
      from = answer.from;
      entries = answer.entries;
      if (!refresh || !list) chosen = 0;
      chosen = Math.min(chosen, entries.length - 1);
      list = true;
      draw();
    }
    function draw() {
      listEl.replaceChildren(
        ...entries.map((c, i) => {
          const li = document.createElement('li');
          li.dataset.i = String(i);
          li.setAttribute('role', 'option');
          li.setAttribute('aria-selected', i === chosen);
          const b = Object.assign(document.createElement('b'), {
            textContent: badge[c.kind] ?? '·',
            className: c.kind,
          });
          const span = Object.assign(document.createElement('span'), { textContent: c.shown });
          const small = Object.assign(document.createElement('small'), { textContent: c.detail });
          li.append(b, span, small);
          return li;
        }),
      );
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
      asked++; // an answer still on its way is not shown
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
        const done = entries[chosen]?.insert === t.value.slice(from, t.selectionStart); // already typed: Enter is a new line
        if (e.key === 'Enter' && done) close();
        else if ((e.key === 'Enter' || e.key === 'Tab') && !cmd && !e.shiftKey) {
          e.preventDefault();
          return accept();
        }
        if (e.key === 'Escape') {
          e.preventDefault();
          e.stopPropagation();
          return close();
        }
        if (['ArrowLeft', 'ArrowRight', 'Home', 'End', 'PageUp', 'PageDown'].includes(e.key) || cmd) close();
      }
      if (e.key === 'Escape' && !cmd) {
        e.preventDefault();
        e.stopPropagation();
        marks = [];
        return open(false);
      } // like Xcode
      if (e.key === ' ' && e.ctrlKey) {
        e.preventDefault();
        return open(false);
      }
      if (cmd && !e.altKey && (e.key === '/' || e.code === 'Slash')) {
        e.preventDefault();
        return toggleComment();
      }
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
      if (e.key === 'Enter' && !cmd && !e.altKey && !e.shiftKey) {
        e.preventDefault();
        marks = [];
        return newline();
      }
      if (e.key === '}' && !cmd && t.selectionStart === t.selectionEnd) {
        const s = t.selectionStart,
          line = t.value.slice(lineStart(s), s);
        if (/^ +$/.test(line) && line.length >= indentUnit.length) {
          e.preventDefault();
          replace(s - indentUnit.length, s, '}');
        }
      }
    });
    return {
      reset() {
        marks = [];
        close();
      },
    };
  }

  return { attach };
})();
