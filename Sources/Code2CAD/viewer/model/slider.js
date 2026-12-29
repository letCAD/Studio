// fills each slider's track up to its thumb: Chrome has no CSS for it, so every way the value changes sets --at
(() => {
  const sync = i => {
    if (i.type === 'range') {
      const lo = +i.min || 0,
        hi = i.max === '' ? 100 : +i.max;
      i.style.setProperty('--at', `${hi > lo ? ((i.valueAsNumber - lo) / (hi - lo)) * 100 : 0}%`);
    }
  };
  for (const key of ['value', 'min', 'max', 'valueAsNumber']) {
    const d = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, key);
    Object.defineProperty(HTMLInputElement.prototype, key, {
      ...d,
      set(v) {
        d.set.call(this, v);
        sync(this);
      },
    });
  }
  addEventListener('input', e => sync(e.target), true);
  new MutationObserver(list => {
    for (const m of list)
      for (const n of /** @type {Iterable<any>} */ (m.addedNodes))
        if (n.querySelectorAll) [n, ...n.querySelectorAll('input')].forEach(sync);
  }).observe(document.documentElement, { childList: true, subtree: true });
  addEventListener('DOMContentLoaded', () => document.querySelectorAll('input').forEach(sync));
})();
