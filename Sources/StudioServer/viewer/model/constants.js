// Constants: the numbers the code keeps in a `let`, under the requirements, shown and changed in the code
import { page } from '../page.js';
import { $ } from '../helpers.js';
import { requirements } from '../building/checks.js';
import { showCode } from '../code/code-pane.js';

export function drawConstants(constants) {
  const count = requirements().length + constants.length;
  $('constants').hidden = !count;
  $('constants').querySelector('small').textContent = count;
  $('lets').replaceChildren(
    ...constants.map(c => {
      const li = Object.assign(document.createElement('li'), {
        title: 'Click to see it in the code, where it is changed',
      });
      li.append(
        Object.assign(document.createElement('b'), { textContent: c.group ? `${c.group}: ${c.label}` : c.label }),
        Object.assign(document.createElement('span'), { textContent: String(+c.value.toFixed(6)) }),
      );
      li.onclick = () => {
        const line = page.code.get(c.file)?.split('\n')[c.line]?.trim();
        if (line) showCode(c.file, line);
      };
      return li;
    }),
  );
}
