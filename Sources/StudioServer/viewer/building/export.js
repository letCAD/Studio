// Exporting a part, or the whole model: the printed parts laid out for a slicer, or everything where it belongs for CAD
import { page } from '../page.js';
import { $, inURL } from '../helpers.js';
import { problems } from './checks.js';
import { edgeRule } from '../tools.js';

// The whole model: the printed parts laid out for a slicer, or everything where it belongs for CAD
export function drawExport() {
  const { report, building } = page.shown;
  const ready = report && !report.draft && !report.focus && building !== 'code' && building !== 'draft';
  for (const b of $('export-menu').querySelectorAll('button'))
    b.disabled = !ready || (b.dataset.file !== 'assembly.step' && !report.parts.length);
  $('export-menu').lastChild.textContent = ready
    ? problems(report).length
      ? 'Some checks failed, see the list on the left'
      : ''
    : report?.focus && !building
      ? 'Show all parts first'
      : building
        ? 'Ready when the exact model is built'
        : 'Press Rebuild first, this is only a draft';
}
export function showExport(on) {
  $('export-menu').hidden = !on;
  $('export').setAttribute('aria-expanded', on);
}
$('export').onclick = () => {
  if (!$('export-menu').hidden) return showExport(false);
  drawExport();
  showExport(true);
  const at = $('export').getBoundingClientRect(),
    menu = $('export-menu');
  menu.style.left = `${Math.max(8, at.left - menu.offsetWidth - 10)}px`;
  menu.style.top = `${Math.max(8, Math.min(at.top - 6, innerHeight - menu.offsetHeight - 8))}px`;
  menu.querySelector('button:enabled')?.focus();
};
for (const b of $('export-menu').querySelectorAll('button'))
  b.onclick = async () => {
    showExport(false);
    const { report, base } = page.shown,
      file = b.dataset.file;
    const reply = await fetch(base + file).catch(() => undefined);
    // an example that was ready to open gets its STEP with its first build here
    if (!reply?.ok)
      return edgeRule.say(
        reply
          ? `The ${b.firstChild.textContent} file isn't made yet, try again in a moment`
          : "Can't export, the builder isn't running",
      );
    const link = Object.assign(document.createElement('a'), {
      href: URL.createObjectURL(await reply.blob()),
      download: `${report.title.replace(/[/\\:]/g, '-')}.${file.split('.').pop()}`,
    });
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 60000);
  };

function download(kind) {
  const { report, base } = page.shown;
  const part = [...report.parts, ...report.references].find(p => p.name === page.menuPart);
  const file = part.file.replace(/^stl\//, `${kind}/`).replace(/\.stl$/, `.${kind}`); // stl/x.stl is step/x.step and 3mf/x.3mf
  Object.assign(document.createElement('a'), { href: base + inURL(file), download: `${part.name}.${kind}` }).click();
  $('menu').hidden = true;
}

$('export-3mf').onclick = () => download('3mf');
$('export-stl').onclick = () => download('stl');
$('export-step').onclick = () => download('step');
