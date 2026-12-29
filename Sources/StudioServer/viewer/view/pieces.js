// The pieces: each part as it is on screen, with its edges and its face where the model is cut, and where it goes when parts are apart
import * as THREE from 'three';
import { page } from '../page.js';
import { $, post } from '../helpers.js';
import { fitRoot } from '../building/fit.js';
import { steppedBack } from '../code/step-back.js';
import { tintOf } from '../model/colours.js';
import { requirementRoot } from '../model/requirements.js';
import { changeMaterials } from '../instant-preview/changes.js';
import { placePreview, previewView } from '../instant-preview/show-preview.js';
import { compared, suggested, tester } from '../tools.js';
import { toolButton } from './cut.js';
import { creases, edgeLines } from './edges.js';
import { apart } from './explode-order.js';
import { camera, controls, fitDistance, inView, plane, scene } from './scene.js';
import { drawIsolation, drawSelection, isShown } from './selection.js';

// the stencil counts walls in front of the cut, so solid plastic gets a flat face there
function stencil(geometry, side, op) {
  const material = new THREE.MeshBasicMaterial({
    side,
    colorWrite: false,
    depthWrite: false,
    depthTest: false,
    clippingPlanes: [plane],
    stencilWrite: true,
    stencilFunc: THREE.AlwaysStencilFunc,
    stencilFail: op,
    stencilZFail: op,
    stencilZPass: op,
  });
  return new THREE.Mesh(geometry, material);
}

// part: name, layer, color and explode offset from the report; lines: its edges, from the file the report names
export function makePiece(part, geometry, lines, order) {
  const name = part.name;
  const group = page.groups.find(g => g.label === part.layer) ?? {
    label: part.layer,
    color: 0x999999,
    on: true,
    clear: 0,
  };
  const tint = tintOf(name, part.color, group);
  const root = new THREE.Group();
  const solid = new THREE.Mesh(
    geometry,
    new THREE.MeshStandardMaterial({ color: tint, roughness: 0.65, side: THREE.DoubleSide }),
  );
  lines ??= creases(geometry);
  const edges = edgeLines(lines);
  const counters = [
    stencil(geometry, THREE.BackSide, THREE.IncrementWrapStencilOp),
    stencil(geometry, THREE.FrontSide, THREE.DecrementWrapStencilOp),
  ];
  const face = new THREE.Mesh(
    new THREE.PlaneGeometry(600, 600),
    new THREE.MeshStandardMaterial({
      color: new THREE.Color(tint).multiplyScalar(0.75),
      roughness: 0.9,
      side: THREE.DoubleSide,
      stencilWrite: true,
      stencilRef: 0,
      stencilFunc: THREE.NotEqualStencilFunc,
      stencilFail: THREE.ReplaceStencilOp,
      stencilZFail: THREE.ReplaceStencilOp,
      stencilZPass: THREE.ReplaceStencilOp,
    }),
  );
  face.onAfterRender = r => r.clearStencil();
  counters.forEach(c => {
    c.renderOrder = order;
  });
  face.renderOrder = order + 0.1;
  solid.renderOrder = edges.renderOrder = 100;
  root.add(solid, edges, ...counters);
  scene.add(root, face);
  return {
    marks: [],
    moved: new THREE.Vector3(),
    written: new THREE.Vector3(),
    lines,
    name,
    group,
    tint,
    json: part.color,
    move: part.explode,
    root,
    solid,
    edges,
    counters,
    face,
    box: new THREE.Box3().setFromBufferAttribute(geometry.getAttribute('position')),
  };
}

export function removePiece(p) {
  scene.remove(p.root, p.face);
  for (const m of p.marks) {
    p.root.remove(m);
    m.geometry.dispose();
  }
  p.root.traverse(o => {
    o.geometry?.dispose();
    o.material?.dispose();
  });
  p.face.geometry.dispose();
  p.face.material.dispose();
}

// where a part is and what is seen of the model, that far apart
const placeOfPiece = (p, spread) =>
  spread ? new THREE.Vector3().fromArray(goesTo(p)).multiplyScalar(spread).add(p.moved) : p.moved.clone();
// as code2cad.json says, or worked out when it says nothing of any part
let apartMoves = {}; // { pieces, moves }, of the model on screen
function goesTo(p) {
  if (page.pieces.some(p => p.move.some(Boolean))) return p.move;
  if (apartMoves.pieces !== page.pieces)
    apartMoves = {
      pieces: page.pieces,
      moves: new Map(
        apart(page.pieces.map(p => p.solid.geometry.getAttribute('position').array)).map((move, i) => [
          page.pieces[i],
          move,
        ]),
      ),
    };
  return apartMoves.moves.get(p) ?? p.move;
}
function boxOfPieces(spread) {
  const all = new THREE.Box3();
  for (const p of page.pieces) if (isShown(p)) all.union(p.box.clone().translate(placeOfPiece(p, spread)));
  if (suggested.showing()) all.union(suggested.box);
  return all.isEmpty() ? page.bounds : all;
}
// a model that is whole in view stays so while its parts move apart, and the view comes back with them, unless it was moved meanwhile
let went;
export function followParts(spread, was) {
  const away = camera.position.clone().sub(controls.target),
    distance = away.length();
  if (!was)
    went = inView()
      ? {
          target: controls.target.clone(),
          distance,
          direction: away.clone(),
          center: boxOfPieces(0).getCenter(new THREE.Vector3()),
        }
      : undefined;
  if (
    went?.at &&
    (went.at.target.distanceTo(controls.target) > distance / 1000 ||
      Math.abs(went.at.distance - distance) > distance / 1000)
  )
    went = undefined;
  if (!went) return;
  const box = boxOfPieces(spread);
  went.at = {
    target: box.getCenter(new THREE.Vector3()).sub(went.center).add(went.target),
    distance: spread ? Math.max(went.distance, fitDistance(went.direction, box)) : went.distance,
  };
  controls.target.copy(went.at.target);
  camera.position.copy(controls.target).addScaledVector(away.normalize(), went.at.distance);
  controls.update();
}

export function arrange() {
  if (page.isolated && !suggested.showing() && page.pieces.length && !page.pieces.some(isShown)) {
    page.isolated = undefined;
    drawIsolation();
    post('/focus', { parts: null });
  }
  const axis = $('axis').value;
  const spread = Number($('explode').value);
  for (const p of page.pieces) p.root.position.copy(placeOfPiece(p, spread));
  page.bounds = boxOfPieces(spread);
  toolButton('explode').setAttribute('aria-pressed', spread > 0);
  toolButton('cut').setAttribute('aria-pressed', !!axis);
  if (axis) {
    const at = THREE.MathUtils.lerp(page.bounds.min[axis], page.bounds.max[axis], Number($('cut').value));
    const sign = page.flipped ? 1 : -1;
    plane.normal.set(0, 0, 0);
    plane.normal[axis] = sign;
    plane.constant = -sign * at;
  }
  if (previewView.tree) placePreview();
  compared.place(axis ? plane : null);
  suggested.clip(axis ? plane : null);
  for (const p of page.pieces) {
    p.root.visible = (tester.shows(p.name) ?? isShown(p)) && !page.previewed.has(p.name); // the instant preview draws it meanwhile
    p.face.visible = p.root.visible && !!axis;
    p.counters.forEach(c => {
      c.visible = !!axis;
    });
    for (const m of [p.solid.material, p.edges.material]) m.clippingPlanes = axis ? [plane] : null;
    if (axis) {
      plane.coplanarPoint(p.face.position);
      p.face.lookAt(p.face.position.clone().add(plane.normal));
    }
  }
  for (const m of changeMaterials) m.clippingPlanes = axis ? [plane] : null;
  fitRoot.visible = requirementRoot.visible =
    spread === 0 &&
    !steppedBack() &&
    !suggested.showing() &&
    !tester.showing() &&
    !page.pieces.some(p => p.moved.lengthSq()); // measured where the parts are put together
  for (const root of [fitRoot, requirementRoot, tester.bent])
    root.traverse(o => {
      if (o.material) o.material.clippingPlanes = axis ? [plane] : null;
    });
  drawSelection();
}

export function placeMoved() {
  for (const p of page.pieces) {
    p.written.set(0, 0, 0);
    for (const m of page.moves) if (m.parts.includes(p.name)) p.written.add(new THREE.Vector3(...m.by));
    p.moved.copy(p.written);
  }
}
