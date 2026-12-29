// A model that was built, brought to the screen in place of the one before
import * as THREE from 'three';
import { STLLoader } from 'three/addons/loaders/STLLoader.js';
import { page } from '../page.js';
import { inURL } from '../helpers.js';
import { drawFit, loadFits } from './fit.js';
import { drawSteps } from './progress.js';
import { drawCode } from '../code/code-pane.js';
import { afterModel, beforeModel } from '../code/step-back.js';
import { loadWorkedOut } from '../code/load-code.js';
import { followNames } from '../editing/parts.js';
import { paintColors } from '../model/colours.js';
import { drawConstants } from '../model/constants.js';
import { drawRequirements } from '../model/requirements.js';
import { drawChanges } from '../instant-preview/changes.js';
import { builtAsShown, hidePreview, previewView } from '../instant-preview/show-preview.js';
import {
  compared,
  edgeTools,
  holeTool,
  mover,
  pushPull,
  repeater,
  ruler,
  sketchTool,
  suggested,
  tester,
} from '../tools.js';
import { makeLayers } from '../view/layers.js';
import { arrange, makePiece, placeMoved, removePiece } from '../view/pieces.js';
import { camera, controls, inView, keepInView, lookFrom } from '../view/scene.js';

export const loader = new STLLoader();

export async function showModel(state) {
  const { base, report } = state;
  page.shownId = report.id;
  const files = [...report.parts, ...report.references];
  let loaded,
    lines,
    count = 0;
  const loadStep = () =>
    drawSteps(
      page.buildSteps.length && document.querySelector('main').classList.contains('loading')
        ? [
            ...page.buildSteps.map(s => ({ ...s, state: 'done' })),
            { key: 'load', label: 'Loading into the viewer', state: 'active', done: count, total: files.length },
          ]
        : null,
    );
  loadStep();
  const overlaps = (report.clearance?.fits ?? []).filter(f => f.file).map(f => f.file);
  let overlapShapes;
  try {
    [loaded, lines, overlapShapes] = await Promise.all([
      Promise.all(
        files.map(f =>
          loader.loadAsync(base + inURL(f.file)).then(g => {
            count++;
            loadStep();
            return g;
          }),
        ),
      ),
      Promise.all(files.map(f => f.edges && fetch(base + inURL(f.edges)).then(r => (r.ok ? r.json() : undefined)))),
      Promise.all(overlaps.map(f => loader.loadAsync(base + inURL(f)))),
    ]);
  } catch {
    page.shownId = undefined; // replaced while loading, the next poll retries
    return;
  }
  if (page.shownId !== report.id) return [...loaded, ...overlapShapes].forEach(g => g.dispose());
  const first = page.pieces.length === 0,
    whole = inView();
  if (state.current !== false) followNames();
  makeLayers(report);
  edgeTools.model();
  holeTool.model();
  sketchTool.model();
  repeater.model();
  suggested.hide();
  beforeModel();
  page.pieces.forEach(removePiece);
  page.pieces = files.map((f, i) => makePiece(f, loaded[i], lines[i], i + 1));
  page.moves = page.moves.filter(m => m.since === report.id); // the others are in this model
  placeMoved();
  afterModel();
  if (previewView.tree && !page.typedShown && builtAsShown(report)) hidePreview(); // the model for these sizes is here
  page.fitShapes.forEach(g => g.dispose());
  page.fitShapes = new Map(overlaps.map((f, i) => [f, overlapShapes[i]]));
  page.fit = report.clearance && { ...report.clearance, title: report.title };
  page.requirements = report.requirements ?? [];
  drawConstants(report.constants ?? []);
  if (page.added && page.pieces.some(p => p.name === page.added.part)) {
    page.selected = page.added.part;
    [page.shownFile, page.shownLine] = [page.added.file, undefined];
    drawCode();
    arrange();
    lookFrom(camera.position.clone().sub(controls.target)); // it's beside what was in view
    page.added = undefined;
  } else {
    arrange();
    if (whole && !first) keepInView();
  }
  mover.model();
  pushPull.model();
  ruler.model();
  compared.built(report, page.pieces, builtAsShown(report));
  drawFit();
  loadFits();
  loadWorkedOut();
  drawRequirements();
  paintColors();
  drawChanges();
  tester.model(report);
  if (!report.draft && !report.focus) redrawThumbnail(page.modelFolder);
  if (first) lookFrom(new THREE.Vector3(...(report.views[0]?.direction ?? [1, -1.3, 0.8])));
}
