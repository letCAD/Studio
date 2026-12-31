// A click on a surface of the model: the line of the code that made it, with an outline round the surface, and the sizes that shape it.
// The program finds the line (letCAD's Tracing), and the sizes come from what each one changes (see instant-preview/size-labels.js).

import * as THREE from 'three';

// ctx: { main, redraw, post, sizes(), at(part): the step it is shown at, line(file, line), look(file, line) lights it, open(file, line) opens the code too,
// inside(part), openInside(part), saved(), names }
export function madeBy(ctx) {
  const card = Object.assign(document.createElement('div'), { id: 'made', hidden: true });
  card.setAttribute('role', 'status');
  ctx.main.append(card);
  let outline = [],
    turn = 0;
  const element = (tag, props, ...children) => {
    const e = Object.assign(document.createElement(tag), props);
    e.append(...children);
    return e;
  };

  function clear() {
    turn++;
    for (const [root, line] of outline) {
      root.remove(line);
      line.geometry.dispose();
      line.material.dispose();
    }
    outline = [];
    card.hidden = true;
    ctx.names().shaping();
    ctx.redraw();
  }

  // whether the line was found: what else a click shows is up to the page
  async function click(piece, hit) {
    clear();
    const mine = turn,
      at = piece.solid.worldToLocal(hit.point.clone()).toArray(),
      out = hit.face.normal.toArray();
    const reply = await ctx
      .post('/pick', {
        values: ctx.sizes(),
        at: ctx.at(piece.name),
        pick: { part: piece.name, points: [at], reach: 0.5, makes: true },
      })
      .catch(() => undefined);
    if (mine !== turn) return true; // clicked again since
    const answer = reply?.ok ? await reply.json() : undefined;
    if (mine !== turn) return true;
    if (!answer?.line || answer.error) return false;
    const text = ctx.line(answer.file, answer.line);
    if (text === undefined) return false;
    for (const points of answer.edges) {
      const line = new THREE.Line(
        new THREE.BufferGeometry().setFromPoints(points.map(p => new THREE.Vector3(...p))),
        new THREE.LineBasicMaterial({ color: 0xe5177b, depthTest: false, transparent: true }),
      );
      line.renderOrder = 200;
      piece.root.add(line);
      outline.push([piece.root, line]);
    }
    ctx.redraw();
    ctx.look(answer.file, answer.line);
    const code = element(
      'button',
      {
        type: 'button',
        className: 'made-line',
        title: 'Show it in the code',
        onclick: () => ctx.open(answer.file, answer.line),
      },
      element('span', {
        textContent: `${answer.file.replace('.swift', '')}, line ${answer.line}${answer.name ? `, ${answer.name}` : ''}`,
      }),
      element('code', { textContent: text.trim() }),
    );
    const sizes = element('div', { className: 'made-sizes' });
    card.replaceChildren(
      code,
      sizes,
      element('button', {
        type: 'button',
        className: 'made-close',
        textContent: '×',
        ariaLabel: 'Close',
        onclick: clear,
      }),
    );
    card.hidden = false;
    ctx.inside(piece.name).then(found => {
      if (mine !== turn || !found) return;
      code.after(
        element(
          'button',
          {
            type: 'button',
            className: 'made-line made-inside',
            title: "Show the part's own code, from letCAD",
            onclick: () => ctx.openInside(piece.name),
          },
          element('span', { textContent: 'Made in letCAD by' }),
          element('code', { textContent: found.name }),
        ),
      );
    });
    const chipOf = item => {
      const chip = element(
        'button',
        {
          type: 'button',
          title: 'Point at it to see all it changes, click to change it',
          onclick: () => ctx.names().open(item, () => chip.getBoundingClientRect()),
        },
        element('b', { textContent: item.name }),
        ` = ${item.value}`,
      );
      chip.onpointerenter = chip.onfocus = () => ctx.names().point(item.key);
      chip.onpointerleave = chip.onblur = () => ctx.names().point(undefined, item.key);
      return chip;
    };
    const row = (text, items) =>
      items.length ? [element('p', {}, element('span', { textContent: text }), ...items.map(chipOf))] : [];
    // a little inside each edge's ends, where only the surfaces beside that edge are
    const rim = answer.edges.flatMap(e =>
      e.length > 2
        ? [e[e.length >> 1], e[e.length >> 2]]
        : [0.1, 0.5, 0.9].map(t => e[0].map((v, k) => v + (e[1][k] - v) * t)),
    );
    let shown;
    if (ctx.at(piece.name)) return true; // what the sizes change is found for the whole part
    ctx.names().shaping(piece.name, at, out, rim, ({ items, edges, left }) => {
      const now = JSON.stringify([items, edges].map(list => list.map(i => [i.key, i.value])).concat(left));
      if (mine !== turn || now === shown) return;
      shown = now;
      sizes.replaceChildren(
        ...row('Moves with', items),
        ...row('Its edges move with', edges),
        ...(left
          ? [element('p', { textContent: 'Finding the sizes that shape it…' })]
          : items.length + edges.length
            ? []
            : [element('p', { textContent: 'No constant or variable changes it' })]),
      );
    });
    return true;
  }

  return { click, clear, shown: () => !card.hidden };
}
