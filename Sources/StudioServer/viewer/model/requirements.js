// Requirements: what the design must meet, from `code2cad: requirement` in the code. Walls and gaps are checked in exact builds, on the
// meshes until Check; where one fails is drawn on the model, larger for the one clicked. Changing one is done in the code
import * as THREE from 'three';
import { page } from '../page.js';
import { $, mmText } from '../helpers.js';
import { requirements } from '../building/checks.js';
import { steppedBack } from '../code/step-back.js';
import { showCode } from '../code/code-pane.js';
import { sizeLabels, tester } from '../tools.js';
import { markChecks } from '../view/panels.js';
import { controls, plane, redraw, scene } from '../view/scene.js';
import { isShown } from '../view/selection.js';

export const requirementRoot = new THREE.Group(); // where requirements fail, drawn by drawRequirements
scene.add(requirementRoot);

// the words come from the server (StudioCore's RequirementText), as the Mac app shows them
const requirementDetail = r => page.workedOut.requirements.details[r.key];

export function drawRequirements() {
  for (const o of [...requirementRoot.children]) {
    requirementRoot.remove(o);
    o.geometry?.dispose();
    o.material?.dispose();
  }
  markChecks();
  const r0 = Math.max(page.bounds.getSize(new THREE.Vector3()).length() * 0.004, 0.12);
  const axis = $('axis').value;
  const add = o => {
    o.material.clippingPlanes = axis ? [plane] : null;
    o.renderOrder = 103;
    requirementRoot.add(o);
  };
  for (const r of requirements()) {
    if (r.status !== 'failed') continue;
    const big = r.key === page.pickedRequirement ? 1.8 : 1,
      color = r.key === page.pickedRequirement ? 0xdb2777 : 0xe11d1d;
    for (const s of r.spots ?? []) {
      const [p, q] = s.points.map(a => new THREE.Vector3(...a));
      for (const at of [p, q]) {
        const dot = new THREE.Mesh(
          new THREE.SphereGeometry(r0 * big, 16, 12),
          new THREE.MeshBasicMaterial({ color, depthTest: false, transparent: true, opacity: 0.9 }),
        );
        dot.position.copy(at);
        add(dot);
      }
      add(
        new THREE.Line(
          new THREE.BufferGeometry().setFromPoints([p, q]),
          new THREE.LineBasicMaterial({ color, depthTest: false, transparent: true }),
        ),
      );
    }
  }
  requirementRoot.visible = Number($('explode').value) === 0 && !steppedBack() && !tester.showing();
  const only = page.pieces.find(p => p.name === page.selected && isShown(p))?.name,
    ofSelected = s => !only || s.part === only || s.other === only;
  // named on the model where they were measured: the failing ones always, the others with the constants, of the selected part if there is one
  sizeLabels.needs(
    requirements()
      .filter(
        r =>
          r.check &&
          (r.status === 'failed'
            ? r.spots?.length
            : r.status === 'met' && r.place && sizeLabels.constants() && ofSelected(r.place)),
      )
      .map(r => ({
        key: r.key,
        name: r.label,
        text: `${mmText((r.spots?.[0] ?? r.place).value)}, needs ${mmText(r.value)}`,
        failed: r.status === 'failed',
        picked: r.key === page.pickedRequirement,
        points: (r.spots?.[0] ?? r.place).points,
        look: () => lookAtRequirement(r),
      })),
  );
  $('requirements').replaceChildren(
    ...requirements().map(r => {
      const li = Object.assign(document.createElement('li'), {
        className: r.status + (r.key === page.pickedRequirement ? ' picked' : ''),
      });
      li.title =
        r.status === 'failed' && r.spots?.length
          ? 'Click to look at where it fails and to see its code'
          : 'Click to see it in the code, where it is changed';
      const name = r.group && r.group !== 'Requirements' ? `${r.group}: ${r.label}` : r.label;
      const value = Object.assign(document.createElement('span'), {
        className: 'value',
        textContent: (r.check ? '≥ ' : '') + mmText(r.value),
      });
      li.append(Object.assign(document.createElement('b'), { textContent: name }), value);
      const detail = requirementDetail(r);
      if (detail) li.append(Object.assign(document.createElement('small'), { textContent: detail }));
      li.onclick = () => {
        const s = r.spots?.[0];
        if (page.pickedRequirement !== r.key && s) {
          controls.target.copy(
            new THREE.Vector3(...s.points[0]).add(new THREE.Vector3(...s.points[1])).multiplyScalar(0.5),
          );
          controls.update();
        }
        lookAtRequirement(r);
      };
      return li;
    }),
  );
  redraw();
}

export function lookAtRequirement(r) {
  page.pickedRequirement = page.pickedRequirement === r.key ? undefined : r.key;
  const line = page.code.get(r.file)?.split('\n')[r.line]?.trim();
  if (line) showCode(r.file, line);
  drawRequirements();
}
