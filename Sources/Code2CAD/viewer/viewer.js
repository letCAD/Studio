// Starts the viewer: draws a frame when something changed, and asks the server what is new. Where everything else is: docs/Code.md
import { page } from './page.js';
import { poll } from './building/follow.js';
import { drawFolders } from './model/files.js';
import { keepUp } from './instant-preview/show-preview.js';
import { ruler, sizeLabels } from './tools.js';
import { showSide } from './view/panels.js';
import { camera, reach, renderer, scene } from './view/scene.js';
// nothing here calls these, they only listen. After the tools, which take a click or a key first
import './view/pointer.js';
import './view/shortcuts.js';
import './view/settings.js';

let drawnAt = 0; // when the last frame was drawn, 0 if nothing changed since
renderer.setAnimationLoop(now => {
  if (drawnAt) keepUp(now - drawnAt);
  drawnAt = page.dirty ? now : 0;
  if (!page.dirty) return;
  page.dirty = false;
  reach();
  renderer.render(scene, camera);
  sizeLabels.place();
  ruler.place();
});

if (localStorage.getItem('code2cad.side') === 'checks') showSide('checks');

drawFolders();
poll();
setInterval(poll, 300);
