// The part a language model suggests, in place of the model until it's taken or put aside. Its files are built by the server
// from a copy of the project (see AskPreview.swift); nothing here changes the model
import * as THREE from 'three';
import { STLLoader } from 'three/addons/loaders/STLLoader.js';
import { creases, edgeLines, lineColor, strengths } from '../view/edges.js';

const inURL = file => file.split('/').map(encodeURIComponent).join('/');

// ctx: { scene, label, changed(): it came or went }
export function suggesting(ctx) {
  const root = new THREE.Group(),
    box = new THREE.Box3();
  let turn = 0,
    on = false;
  ctx.scene.add(root);

  function empty() {
    for (const o of root.children) {
      o.geometry.dispose();
      o.material.dispose();
    }
    root.clear();
    box.makeEmpty();
  }
  // gives whether it's there now
  async function show({ base, parts }) {
    const mine = ++turn;
    const loaded = await Promise.all(
      parts.map(async p => [
        p,
        await new STLLoader().loadAsync(base + inURL(p.file)),
        p.edges && (await fetch(base + inURL(p.edges)).then(r => (r.ok ? r.json() : undefined))),
      ]),
    );
    if (mine !== turn) return false;
    empty();
    for (const [part, geometry, lines] of loaded) {
      const color = new THREE.Color(part.color),
        clear = part.ghost ? 0.6 : 0;
      const solid = new THREE.Mesh(
        geometry,
        new THREE.MeshStandardMaterial({
          color,
          roughness: 0.65,
          side: THREE.DoubleSide,
          transparent: !!clear,
          opacity: 1 - clear,
          depthWrite: !clear,
        }),
      );
      const edges = edgeLines(lines ?? creases(geometry)),
        u = edges.material.uniforms;
      u.uSharp.value.copy(lineColor(color, strengths.sharp));
      u.uSmooth.value.copy(lineColor(color, strengths.smooth));
      solid.renderOrder = edges.renderOrder = 100;
      root.add(solid, edges);
      box.union(new THREE.Box3().setFromBufferAttribute(geometry.getAttribute('position')));
    }
    on = true;
    ctx.label.hidden = false;
    ctx.changed();
    return true;
  }
  function hide() {
    turn++;
    if (!on) return;
    on = false;
    ctx.label.hidden = true;
    empty();
    ctx.changed();
  }
  return {
    show,
    hide,
    showing: () => on,
    box,
    clip(plane) {
      for (const o of root.children) o.material.clippingPlanes = plane ? [plane] : null;
    },
  };
}
