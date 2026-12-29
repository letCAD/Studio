// For the type checks only, see docs/Code.md: the page doesn't load this file
import 'three';

declare global {
  // An element found by a selector, or that an event is from, can be of any kind, and the page knows which one it asked for
  interface Node {
    contains(other: any): boolean;
  }
  interface ParentNode {
    querySelector(selectors: string): any;
    querySelectorAll(selectors: string): NodeListOf<any>;
  }
  interface Element {
    closest(selector: string): any;
    setAttribute(name: string, value: string | number | boolean): void;
  }
  interface EventTarget {
    closest: any;
    matches: any;
    value: any;
    blur: any;
  }
  interface HTMLElement {
    requestSubmit: any;
    elements: any;
    select: any;
    selectionStart: any;
  }
  interface CSSStyleDeclaration {
    setProperty(name: string, value: string | number | null): void;
  }
  interface Storage {
    setItem(key: string, value: string | number | boolean): void;
  }

  // What tree.js shares with the start page, which has no modules
  function folderTree(folder: any, options: any): HTMLElement;
  function thumbnail(path: string): HTMLElement;
  function redrawThumbnail(path: string): void;
  interface Window {
    folderTree: any;
    thumbnail: any;
    redrawThumbnail: any;
  }
}

// what is taken out of a group again can be a mesh or a line, which have these
declare module 'three' {
  interface Object3D {
    geometry: any;
    material: any;
  }
}
