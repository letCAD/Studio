// Clicks on the model: for the tool that is on, or else the part under the pointer, its code or its menu
import { page } from '../page.js';
import { showPart } from '../code/library-code.js';
import { clicked, edgeRule, edgeTools, holeTool, mover, pushPull, ruler, sketchTool, tester } from '../tools.js';
import { hitAt, pieceAt } from './hit.js';
import { openAddMenu, openMenu } from './part-menu.js';
import { renderer } from './scene.js';
import { select } from './selection.js';

// without dragging, a click shows the code of that part and a right-click its menu, or the one to add a part where there is none
let pressedAt;
renderer.domElement.addEventListener('pointerdown', e => {
  pressedAt = [e.clientX, e.clientY];
});
renderer.domElement.addEventListener('pointerup', e => {
  if (!pressedAt || Math.hypot(e.clientX - pressedAt[0], e.clientY - pressedAt[1]) > 4) return;
  if (edgeTools.on()) return e.button === 0 && !e.ctrlKey ? edgeTools.click(hitAt(e), e.shiftKey) : undefined;
  if (holeTool.on()) return e.button === 0 && !e.ctrlKey ? holeTool.click(hitAt(e)) : undefined;
  if (sketchTool.on()) return e.button === 0 && !e.ctrlKey ? sketchTool.click(hitAt(e)) : undefined;
  if (pushPull.on()) return e.button === 0 && !e.ctrlKey ? pushPull.click(hitAt(e)) : undefined;
  if (mover.on()) return e.button === 0 && !e.ctrlKey ? mover.click(hitAt(e)) : undefined;
  if (ruler.on()) return e.button === 0 && !e.ctrlKey ? ruler.click(e) : undefined;
  if (e.button === 0 && e.altKey) {
    const found = hitAt(e);
    if (found) edgeRule.click(found.piece, found.hit, e.shiftKey);
    return;
  }
  if (tester.picking()) return e.button === 0 ? tester.click(hitAt(e)) : undefined;
  const piece = pieceAt(e);
  clicked.clear();
  select(piece?.name);
  const menu = e.button === 2 || (e.button === 0 && e.ctrlKey);
  if (!piece) return menu ? openAddMenu(e.clientX, e.clientY) : undefined;
  if (menu) return openMenu(piece.name, e);
  if (e.button !== 0) return;
  // the line that made the surface, or the part where that can't be told
  clicked.click(piece, hitAt(e).hit).then(found => {
    if (!found && page.selected === piece.name) showPart(piece.name, piece.group);
  });
});
