// Small helpers for the whole page: an element by its id, a request to the server, and what a key press is meant for
import { page } from './page.js';

/** @type {(id: string) => any} */
export const $ = id => document.getElementById(id);

export const hex = value => parseInt(value.slice(1), 16);

// a part's file in a URL: its name can have a space, # or %
export const inURL = file => file.split('/').map(encodeURIComponent).join('/');

export const spoken = part => part.replaceAll(/[-_]/g, ' ').replace(/^./, c => c.toUpperCase());

export const inField = e =>
  e.target.closest(
    '#code, textarea, select, [contenteditable], dialog, .menu, input:not([type=range], [type=checkbox])',
  );

export const forModel = e =>
  !(e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || e.repeat || page.editing || inField(e)) &&
  page.pieces.length > 0 &&
  !document.querySelector('dialog[open], .menu:not([hidden])');

export const mmText = n => `${+n.toFixed(2)} mm`;

export const post = (path, values) =>
  fetch(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(values) });

export const escape = t => t.replace(/&/g, '&amp;').replace(/</g, '&lt;');
