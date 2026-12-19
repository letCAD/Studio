// which sizes a layer's code reads: its function, and the project's functions that one calls, a few levels down
// texts: Map of file name to Swift text; returns a test for a size's owner and field, or null if the code isn't found
window.relatedSizes = (texts, file, find, levels = 4) => {
  const text = texts.get(file);
  const start = text?.indexOf(find) ?? -1;
  if (start < 0) return null;

  const owners = (t) => [...t.matchAll(/^(?:public\s+)?(?:final\s+)?(?:struct|extension|class|enum)\s+(\w+)/gm)];
  const ownerAt = (t, at) => owners(t).filter(m => m.index <= at).pop()?.[1];
  // the braces after `at`: a function's body, or a struct's
  const block = (t, at) => {
    const open = t.indexOf('{', at);
    if (open < 0) return '';
    let depth = 0;
    for (let i = open; i < t.length; i++) {
      if (t[i] === '{') depth++;
      else if (t[i] === '}' && --depth === 0) return t.slice(open, i + 1);
    }
    return t.slice(open);
  };
  const defs = new Map();  // functions and computed properties by name: where each one with that name is
  for (const [f, t] of texts) for (const m of t.matchAll(/\bfunc\s+(\w+)|\bvar\s+(\w+)\s*:[^=\n{]*\{/g)) {
    const name = m[1] ?? m[2];
    if (!defs.has(name)) defs.set(name, []);
    defs.get(name).push({ f, at: m.index, owner: ownerAt(t, m.index) });
  }

  const qualified = new Set(), bare = new Set(), visited = new Set();  // bare: "Owner.field", read inside Owner without a dot
  const visit = (f, at, owner, depth) => {
    const key = `${f}:${at}`;
    if (visited.has(key)) return;
    visited.add(key);
    const body = block(texts.get(f), at).replace(/\/\/.*$/gm, '').replace(/"(?:\\.|[^"\\])*"/g, '""');
    for (const m of body.matchAll(/(\.)?\b([A-Za-z_]\w*)\b/g)) (m[1] ? qualified.add(m[2]) : bare.add(`${owner}.${m[2]}`));
    if (depth >= levels) return;
    for (const m of body.matchAll(/(?:(\w+)\s*\.\s*)?\b(\w+)\b/g)) {
      const found = defs.get(m[2]);
      if (!found) continue;
      const receiver = m[1]?.toLowerCase();
      // several functions share a name, such as build: the one on the type the receiver is named after
      const picked = found.length === 1 ? found
        : receiver && receiver !== 'self' ? found.filter(d => d.owner?.toLowerCase().includes(receiver))
        : found.filter(d => d.owner === owner);
      for (const d of picked) visit(d.f, d.at, d.owner, depth + 1);
    }
  };
  const own = find.match(/^(?:struct|extension|class|enum)\s+(\w+)/)?.[1];
  visit(file, start, own ?? ownerAt(text, start), 0);
  return (owner, field) => qualified.has(field) || bare.has(`${owner}.${field}`);
};
