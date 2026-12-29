// Where a constant is declared, found in the page: a label on the model needs it on each frame of a drag, and right after a
// save, before the server has read the file again. Names in a sketch's rules are looked up by the server, in StudioEditing

// where a name used on a line of the file is declared, as { line, column, old }, from 0, with the number it is set to; { line } when that
// isn't a number. The innermost of the braces around that line that has it wins, as in Swift
export function declaration(lines, used, name) {
  const word = `(?<![\\p{L}\\p{N}_.])${name}`,
    sets = new RegExp(`${word}\\s*(?::\\s*[\\p{L}\\p{N}_.]+\\s*)?=(?!=)\\s*`, 'u'),
    typed = new RegExp(`${word}\\s*:`, 'u');
  const found = [],
    around = [0];
  let scopes,
    next = 1;
  lines.forEach((full, line) => {
    const text = full.replace(/"(?:[^"\\]|\\.)*"/g, s => ' '.repeat(s.length)).replace(/\/\/.*/, '');
    if (line === used) scopes = [...around];
    const keyword = text.search(/\b(let|var)\s/),
      at = keyword < 0 ? null : (sets.exec(text) ?? typed.exec(text));
    const name = at && at.index > keyword ? at.index : -1;
    for (let i = 0; i < text.length; i++) {
      if (i === name) {
        const column = i + at[0].length,
          old = at[0].includes('=') ? /^\d+(\.\d+)?(?=\s*($|[,;}]))/.exec(text.slice(column))?.[0] : undefined;
        found.push({ scope: around.at(-1), line, ...(old && { column, old }) });
      }
      if (text[i] === '{') around.push(next++);
      else if (text[i] === '}' && around.length > 1) around.pop();
    }
  });
  for (const scope of scopes?.reverse() ?? []) {
    const here = found.find(f => f.scope === scope);
    if (here) {
      const { scope: _, ...place } = here;
      return place;
    }
  }
}
