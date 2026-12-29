// The Mac's names for the keys, as the page's text has them, and those of other computers
const isMac = /Mac|iPhone|iPad/.test(navigator.platform);
const keys = text =>
  isMac
    ? text
    : text
        .replaceAll('⌘', 'Ctrl+')
        .replaceAll('⇧-', 'Shift-')
        .replaceAll('⇧', 'Shift+')
        .replaceAll('⌥-', 'Alt-')
        .replace(/⌥(?=[^ ]|$)/g, 'Alt+')
        .replaceAll('⌥', 'Alt');
