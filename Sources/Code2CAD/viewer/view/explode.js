// The key E for the exploded view: a tap lets the parts glide apart or back together, and scrolling while it is held sets how far

const held = 500; // ms: a key down for longer isn't a tap
const pause = 100; // ms without a scroll event: the next one is a new scroll. A trackpad sends them on for a while after the fingers left
const across = 500; // px of scrolling, from together to all the way apart
const line = 16,
  page = 400; // px, for a mouse that counts in those

// ctx: { slider, arrange(), follow(spread, was): the camera goes along, free(e): whether a key is for the model, start(): whether there is something to move, scrolls(on) }
export function exploding(ctx) {
  let spread = 0; // how far apart they are, 0...1
  let far = 1; // how far a tap takes them, as last set
  let goal; // where they are gliding to
  let frame;
  let key; // while E is down: { at, tap, scrolled }
  let scroll = { at: -Infinity, ours: false }; // the last scroll, and whether it began with E down

  function show(to) {
    ctx.follow(to, spread);
    spread = ctx.slider.value = to;
    ctx.arrange();
  }
  function halt() {
    cancelAnimationFrame(frame);
    goal = undefined;
  }
  function glide(to) {
    halt();
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return show(to);
    const from = spread,
      start = performance.now();
    goal = to;
    const step = now => {
      const t = Math.min(Math.max(now - start, 0) / 450, 1);
      show(t < 1 ? from + (to - from) * (1 - (1 - t) ** 3) : to);
      if (t < 1) frame = requestAnimationFrame(step);
      else goal = undefined;
    };
    frame = requestAnimationFrame(step);
  }
  const keep = () => {
    far = spread < 0.05 ? 1 : spread;
  }; // closer than that a tap would seem to do nothing

  function release() {
    if (key?.scrolled) ctx.scrolls(false);
    key = undefined;
  }

  addEventListener('keydown', e => {
    if (key && !e.repeat) key.tap = false; // another key with it
    if (e.key.toLowerCase() !== 'e' || !ctx.free(e)) return;
    e.preventDefault();
    if (ctx.start()) key = { at: e.timeStamp, tap: true };
  });
  addEventListener('keyup', e => {
    if (!key || e.key.toLowerCase() !== 'e') return;
    if (key.tap && e.timeStamp - key.at < held) glide((goal ?? spread) > 0 ? 0 : far);
    release();
  });
  addEventListener('blur', release); // its keyup goes to another window

  // before the camera's zoom, which has the rest of the scrolling. Pinching comes as scrolling with ctrl, and stays zoom
  addEventListener(
    'wheel',
    e => {
      if (e.ctrlKey) {
        if (key) key.tap = false;
        return;
      }
      if (e.timeStamp - scroll.at > pause) scroll.ours = !!key;
      scroll.at = e.timeStamp;
      if (!scroll.ours) return;
      e.preventDefault();
      e.stopImmediatePropagation();
      if (!key) return; // what a trackpad sends on after E is let go
      if (!key.scrolled) {
        halt();
        key.tap = false;
        key.scrolled = true;
        ctx.scrolls(true);
      }
      const by = (e.deltaY * [1, line, page][e.deltaMode]) / across;
      show(Math.min(Math.max(spread + (isMac ? by : -by), 0), 1)); // fingers or wheel up is apart, as each system scrolls by default
      keep();
    },
    { capture: true, passive: false },
  );

  ctx.slider.addEventListener('input', () => {
    halt();
    show(Number(ctx.slider.value));
    keep();
  });
  return {
    together() {
      halt();
      if (spread) show(0);
    },
    reset() {
      halt();
      release();
      spread = ctx.slider.value = 0;
      far = 1;
    }, // for another model
  };
}
