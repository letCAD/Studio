// Light, dark, or as the computer is set. Not a module, and first on both pages, so they open in the right colours at once.
// style.css has both colours of everything, in light-dark()
const computerIsDark = matchMedia('(prefers-color-scheme: dark)');
const theme = {
  /** @returns {string} light, dark or auto */
  get chosen() {
    return localStorage.getItem('code2cad.theme') ?? 'auto';
  },
  get dark() {
    return this.chosen === 'auto' ? computerIsDark.matches : this.chosen === 'dark';
  },
  choose(name) {
    localStorage.setItem('code2cad.theme', name);
    this.show();
  },
  show() {
    document.documentElement.style.colorScheme = this.chosen === 'auto' ? '' : this.chosen;
    dispatchEvent(new Event('theme')); // for what is drawn without style.css
  },
};
computerIsDark.addEventListener('change', () => theme.show());
theme.show();
