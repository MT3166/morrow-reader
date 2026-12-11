function layerFor(node) {
  const element = node?.nodeType === Node.ELEMENT_NODE ? node : node?.parentElement;
  return element?.closest('.textLayer');
}

function boundary(container, node, offset) {
  const layer = layerFor(node);
  const page = layer?.closest('.page');
  if (!page || !container.contains(page)) return null;
  const preceding = document.createRange();
  preceding.selectNodeContents(layer);
  preceding.setEnd(node, offset);
  return { page: Number(page.dataset.pageNumber), offset: preceding.toString().length };
}

export function rememberSelection(container, selection) {
  if (!selection?.rangeCount || selection.isCollapsed) return null;
  const range = selection.getRangeAt(0);
  const start = boundary(container, range.startContainer, range.startOffset);
  const end = boundary(container, range.endContainer, range.endOffset);
  return start && end ? { start, end } : null;
}

function textLayer(container, page) {
  return container.querySelector(`.page[data-page-number="${page}"] .textLayer:not([hidden])`);
}

function nodeAt(layer, offset, end) {
  if (!layer) return null;
  const tree = document.createTreeWalker(layer, NodeFilter.SHOW_TEXT);
  let last;
  for (let node = tree.nextNode(); node; node = tree.nextNode()) {
    const length = node.length;
    if (offset < length || (end && offset === length)) return [node, offset];
    offset -= length;
    last = node;
  }
  return last && offset === 0 ? [last, last.length] : null;
}

const restoredHighlight = 'morrow-restored-selection';

export function clearRestoredSelection() {
  CSS.highlights.delete(restoredHighlight);
}

export function showPageSelection(container, { start, end }) {
  const highlight = new Highlight();
  for (const page of container.querySelectorAll('.page[data-page-number]')) {
    const number = Number(page.dataset.pageNumber);
    if (number < start.page || number > end.page) continue;
    const layer = page.querySelector('.textLayer:not([hidden])');
    if (!layer) continue;
    const range = document.createRange();
    range.selectNodeContents(layer);
    if (number === start.page) {
      const first = nodeAt(layer, start.offset, false);
      if (!first) continue;
      range.setStart(...first);
    }
    if (number === end.page) {
      const last = nodeAt(layer, end.offset, true);
      if (!last) continue;
      range.setEnd(...last);
    }
    highlight.add(range);
  }
  CSS.highlights.set(restoredHighlight, highlight);
}

export function showSelection(container, { start, end }) {
  const first = nodeAt(textLayer(container, start.page), start.offset, false);
  const last = nodeAt(textLayer(container, end.page), end.offset, true);
  if (!first || !last) return false;
  getSelection().setBaseAndExtent(...first, ...last);
  return true;
}

export function findSelection(container, page, text) {
  const index = textLayer(container, page)?.textContent.indexOf(text) ?? -1;
  return index < 0 ? null : { start: { page, offset: index }, end: { page, offset: index + text.length } };
}
