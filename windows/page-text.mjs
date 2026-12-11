const cjkEnd = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]$/u;
const cjkStart = /^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}，。！？、；：）】》]/u;

function joinText(left, right, gap = 0) {
  if (!left) return right;
  if (!right) return left;
  if (/\s$/u.test(left) || /^\s/u.test(right)) return left + right;
  if (cjkEnd.test(left) && cjkStart.test(right)) return left + right;
  if (/^[,.!?;:)}\]]/u.test(right)) return left + right;
  return left + (gap >= 0 ? ' ' : '') + right;
}

export async function readPageText(pdf, pageNumber) {
  const page = await pdf.getPage(pageNumber);
  const content = await page.getTextContent();
  const viewport = typeof page.getViewport === 'function' ? page.getViewport({ scale: 1 }) : null;
  const transform = viewport?.transform;
  const validViewport = Number.isFinite(viewport?.width) && viewport.width > 0 && Number.isFinite(viewport?.height) && viewport.height > 0
    && Array.isArray(transform) && transform.length === 6 && transform.every(Number.isFinite)
    && transform[0] > 0 && transform[3] < 0 && transform[1] === 0 && transform[2] === 0;
  const items = content.items.filter(item => typeof item.str === 'string' && item.str.trim() && Array.isArray(item.transform))
    .map(item => ({
      text: item.str,
      x: item.transform[4],
      y: item.transform[5],
      width: Math.abs(item.width || 0),
      size: Math.abs(item.height || Math.hypot(item.transform[2], item.transform[3]) || 10),
      transform: item.transform,
      fontName: item.fontName,
    }));
  if (!items.length) return [];

  for (const item of items) {
    const matrix = item.transform;
    if (!validViewport || !matrix.every(Number.isFinite) || matrix[0] <= 0 || matrix[3] <= 0 || matrix[1] !== 0 || matrix[2] !== 0 || item.width <= 0) continue;
    const style = content.styles?.[item.fontName];
    const ascent = Number.isFinite(style?.ascent) ? style.ascent : 0.8;
    const descent = Number.isFinite(style?.descent) ? style.descent : ascent - 1;
    const x = transform[0] * item.x + transform[4];
    const y = transform[3] * (item.y + item.size * ascent) + transform[5];
    const width = transform[0] * item.width;
    const height = -transform[3] * item.size * (ascent - descent);
    if ([x, y, width, height].every(Number.isFinite) && x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= viewport.width && y + height <= viewport.height) {
      item.rect = { x, y, width, height };
    }
  }

  items.sort((a, b) => b.y - a.y || a.x - b.x);
  const rows = [];
  for (const item of items) {
    let row = rows.find(candidate => Math.abs(candidate.y - item.y) <= Math.min(candidate.size, item.size) * 0.35);
    if (!row) {
      row = { y: item.y, size: item.size, items: [] };
      rows.push(row);
    }
    row.items.push(item);
  }

  const union = (a, b) => {
    const x = Math.min(a.x, b.x);
    const y = Math.min(a.y, b.y);
    return { x, y, width: Math.max(a.x + a.width, b.x + b.width) - x, height: Math.max(a.y + a.height, b.y + b.height) - y };
  };
  const lines = [];
  for (const row of rows) {
    row.items.sort((a, b) => a.x - b.x);
    let line;
    for (const item of row.items) {
      const gap = line ? item.x - line.right : 0;
      if (!line || gap > Math.max(40, item.size * 4)) {
        line = { text: item.text, x: item.x, right: item.x + item.width, y: item.y, size: item.size, rect: item.rect };
        lines.push(line);
      } else {
        line.text = joinText(line.text, item.text, gap > item.size * 0.12 ? gap : -1);
        line.right = Math.max(line.right, item.x + item.width);
        line.size = Math.max(line.size, item.size);
        line.rect = line.rect && item.rect ? union(line.rect, item.rect) : undefined;
      }
    }
  }

  const sizes = items.map(item => item.size).sort((a, b) => a - b);
  const bodySize = sizes[Math.floor(sizes.length / 2)];
  const ordered = lines.sort((a, b) => b.y - a.y || a.x - b.x);
  const minX = Math.min(...lines.map(line => line.x));
  const maxX = Math.max(...lines.map(line => line.right));
  const minGap = Math.max(36, bodySize * 3);
  let gutter;
  for (const fraction of [0.4, 0.45, 0.5, 0.55, 0.6]) {
    const cut = minX + (maxX - minX) * fraction;
    const left = lines.filter(line => line.right <= cut);
    const right = lines.filter(line => line.x >= cut);
    const support = Math.min(left.length, right.length);
    if (support < 2 || left.length + right.length < lines.length * 0.6 || support <= (gutter?.support ?? 0)) continue;
    if (Math.min(left[0].y, right[0].y) <= Math.max(left.at(-1).y, right.at(-1).y)) continue;
    const leftEdge = Math.max(...left.map(line => line.right));
    const rightEdge = Math.min(...right.map(line => line.x));
    if (rightEdge - leftEdge >= minGap) gutter = { cut: (leftEdge + rightEdge) / 2, support };
  }

  const readingOrder = [];
  if (gutter) {
    let left = [];
    let right = [];
    for (const line of ordered) {
      if (line.right <= gutter.cut) left.push({ ...line, column: 'left' });
      else if (line.x >= gutter.cut) right.push({ ...line, column: 'right' });
      else {
        readingOrder.push(...left, ...right, line);
        left = [];
        right = [];
      }
    }
    readingOrder.push(...left, ...right);
  } else readingOrder.push(...ordered);

  const blocks = [];
  let previous;
  for (const line of readingOrder) {
    const text = line.text.trim();
    if (!text) continue;
    const kind = line.size >= bodySize * 1.3 ? 'heading' : 'paragraph';
    const sameColumn = previous?.column === line.column;
    const gap = previous ? previous.y - line.y : Infinity;
    if (kind === 'paragraph' && previous && previous.kind === 'paragraph' && sameColumn && gap > 0 && gap <= Math.max(previous.size, line.size) * 1.55) {
      const block = blocks[blocks.length - 1];
      block.text = joinText(block.text, text);
      if (block.layout && line.rect) {
        block.layout.erase = union(block.layout.erase, line.rect);
        block.layout.box = { ...block.layout.erase };
        block.layout.eraseRects.push(line.rect);
        block.layout.fontSize = Math.max(block.layout.fontSize, line.size * -transform[3]);
      } else delete block.layout;
    } else {
      const block = { text, kind };
      if (line.rect) block.layout = { id: blocks.length, erase: { ...line.rect }, box: { ...line.rect }, fontSize: line.size * -transform[3], eraseRects: [line.rect] };
      blocks.push(block);
    }
    previous = { ...line, kind };
  }
  const overlapping = new Set();
  for (let i = 0; i < blocks.length; i++) {
    const a = blocks[i].layout?.box;
    if (!a) continue;
    for (let j = i + 1; j < blocks.length; j++) {
      const b = blocks[j].layout?.box;
      if (b && a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height) {
        overlapping.add(i);
        overlapping.add(j);
      }
    }
  }
  for (const index of overlapping) delete blocks[index].layout;
  return blocks;
}

export function splitPageText(blocks, maximumLength) {
  if (!Number.isSafeInteger(maximumLength) || maximumLength < 1) throw new RangeError('maximumLength must be a positive integer');
  const chunks = [];
  for (const { text, kind, layout } of blocks) {
    let start = 0;
    while (start < text.length) {
      let end = Math.min(start + maximumLength, text.length);
      if (end < text.length && /[\uD800-\uDBFF]/u.test(text[end - 1]) && /[\uDC00-\uDFFF]/u.test(text[end])) end--;
      if (end === start) throw new RangeError('maximumLength cannot accommodate a Unicode character');
      if (end < text.length) {
        const portion = text.slice(start, end);
        let boundary = -1;
        for (const match of portion.matchAll(/[.!?。！？]+(?:\s+|$)|\s+/gu)) {
          const candidate = match.index + match[0].length;
          if (candidate >= portion.length * 0.5) boundary = candidate;
        }
        if (boundary > 0) end = start + boundary;
      }
      const chunk = { text: text.slice(start, end), kind };
      if (layout) chunk.layout = layout;
      chunks.push(chunk);
      start = end;
    }
  }
  return chunks;
}
