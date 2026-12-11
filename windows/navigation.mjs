const chapterPrefix = /^(?:(?:chapter|section|part|book|appendix)\s+(?:\d+|[ivxlcdm]+|[a-z])(?=$|[\s.:、\-–—])|第\s*[\d〇零一二三四五六七八九十百千两兩]+\s*[章节節篇部卷回]|附[录錄](?:\s|[a-z\d:]|$))/iu;
const numbered = /^(?:\d{1,3}(?:\.\d{1,3})+\.?\s*|\d{1,3}[.、)]\s*|[ivxlcdm]+[.)]\s+|[一二三四五六七八九十]+、\s*)\p{L}/iu;
const standalone = /^(?:(?:chapter|section|part|book|appendix)\s+(?:\d+|[ivxlcdm]+|[a-z])|第\s*[\d〇零一二三四五六七八九十百千两兩]+\s*[章节節篇部卷回]|附[录錄]|\d{1,3}(?:\.\d{1,3})+|\d{1,3}[.)、])[\s.:、\-–—]*$/iu;
const common = new Set(['abstract', 'introduction', 'preface', 'conclusion', 'conclusions', 'references', 'bibliography', '摘要', '引言', '绪论', '前言', '结论', '参考文献', '致谢']);
const contents = /^(?:table of contents|contents|目\s*[录錄])$/iu;

function style(text) {
  if (text.length < 2 || text.length > 110 || !/\p{L}/u.test(text) || /[.。!?！？;；,，]$/u.test(text) || /(?:[.·…．]\s*){2,}[\divxlcdm]+$/iu.test(text) || /^(?:(?:fig(?:ure)?\.?|table|chart)\s+|[图圖表]\s*)\d/iu.test(text)) return null;
  if (common.has(text.toLowerCase()) || chapterPrefix.test(text)) return 'chapter';
  if (text.split(' ').length > 16) return null;
  return numbered.test(text) ? 'numbered' : 'title';
}

function pageLines(page, content) {
  const viewport = page.getViewport?.({ scale: 1, rotation: 0 });
  const view = page.view ?? [0, 0, 612, 792];
  const width = viewport?.width ?? view[2] - view[0];
  const height = viewport?.height ?? view[3] - view[1];
  const point = (x, y) => viewport ? viewport.convertToViewportPoint(x, y) : [x - view[0], view[3] - y];
  const items = [];
  for (const item of content.items) {
    if (typeof item.str !== 'string' || !item.str.trim() || !item.transform) continue;
    const [a, b, c, d, x, y] = item.transform;
    const size = item.height || Math.hypot(c, d) || Math.hypot(a, b);
    if (size < 0.5 || size > 500) continue;
    const start = point(x, y);
    const magnitude = Math.hypot(a, b) || 1;
    const end = point(x + item.width * a / magnitude, y + item.width * b / magnitude);
    const font = content.styles?.[item.fontName];
    let loadedFont;
    try { loadedFont = page.commonObjs?.get(item.fontName); } catch { /* font may not be loaded yet */ }
    const bold = loadedFont?.bold === true || /bold|black|heavy|semibold|demi/i.test([item.fontName, font?.fontFamily, loadedFont?.name, loadedFont?.fontFamily].filter(Boolean).join(' '));
    items.push({ text: item.str, x: Math.min(start[0], end[0]), end: Math.max(start[0], end[0]), y: (start[1] + end[1]) / 2, size, bold });
  }
  // PDF.js can return both columns as a single text item with a whitespace gutter.
  const splitItems = items.filter(item => /\S\s{3,}\S/u.test(item.text));
  if (splitItems.length >= 3) {
    for (const item of splitItems) {
      const match = /\s{3,}/u.exec(item.text);
      const span = item.end - item.x;
      const leftEnd = item.x + span * match.index / item.text.length;
      const rightStart = item.x + span * (match.index + match[0].length) / item.text.length;
      if (leftEnd < width * 0.65 && rightStart > width * 0.36 && rightStart - leftEnd >= 20) {
        items.push({ ...item, text: item.text.slice(match.index + match[0].length), x: rightStart });
        item.text = item.text.slice(0, match.index);
        item.end = leftEnd;
      }
    }
  }
  items.sort((a, b) => a.y - b.y || a.x - b.x);
  const lines = [];
  for (const item of items) {
    let row = lines.findLast(line => Math.abs(line.y - item.y) <= Math.max(item.size * 0.35, 1) && item.x >= line.end - item.size && item.x <= line.end + item.size * 2);
    if (!row) { row = { ...item }; lines.push(row); continue; }
    const space = item.x - row.end > item.size * 0.19 && !row.text.endsWith(' ') && !item.text.startsWith(' ');
    row.text += (space ? ' ' : '') + item.text;
    row.end = Math.max(row.end, item.end);
    row.size = Math.max(row.size, item.size);
  }
  return { width, height, lines: lines.map(line => ({ ...line, text: line.text.normalize('NFKC').trim().replace(/\s+/gu, ' ') })).filter(line => line.text) };
}

function gutterFor(lines, width, height) {
  const body = lines.filter(line => line.text.length >= 6 && !atEdge(line, height));
  let best = null;
  for (let fraction = 0.36; fraction <= 0.65; fraction += 0.02) {
    const x = width * fraction;
    const left = body.filter(line => line.end <= x);
    const right = body.filter(line => line.x >= x);
    const support = Math.min(left.length, right.length);
    if (support < 3 || (left.length + right.length) * 4 < body.length * 3) continue;
    const overlap = Math.min(Math.max(...left.map(l => l.y)), Math.max(...right.map(l => l.y))) - Math.max(Math.min(...left.map(l => l.y)), Math.min(...right.map(l => l.y)));
    const leftEdge = Math.max(...left.map(l => l.end));
    const rightEdge = Math.min(...right.map(l => l.x));
    if (overlap >= 24 && rightEdge - leftEdge >= 20 && (!best || support > best.support)) best = { x: (leftEdge + rightEdge) / 2, support };
  }
  return best?.x;
}
function atEdge(line, height) { return line.y <= height * 0.09 || line.y >= height * 0.91; }
function dominant(sizes) {
  return [...sizes.entries()].sort((a, b) => b[1] - a[1] || a[0] - b[0])[0]?.[0] / 2 || undefined;
}
function addSize(sizes, line) {
  const size = Math.round(line.size * 2);
  sizes.set(size, (sizes.get(size) ?? 0) + line.text.length);
}
function readingGroups(lines, gutter) {
  const ordered = [...lines].sort((a, b) => a.y - b.y || a.x - b.x);
  if (gutter === undefined) return [ordered];
  const groups = [];
  let left = [], right = [];
  for (const line of ordered) {
    if (line.end <= gutter) left.push(line);
    else if (line.x >= gutter) right.push(line);
    else { groups.push(left, right, [line]); left = []; right = []; }
  }
  groups.push(left, right);
  return groups.filter(group => group.length);
}
function joins(next, last, first, title, bodySize) {
  const label = standalone.test(last.text);
  const gap = next.y - last.y;
  return (label || !/[.。!?！？;；]$/u.test(last.text)) && style(next.text) === 'title' && title.length + next.text.length < 110 &&
    Math.abs(next.size - first.size) <= 0.6 && first.bold === next.bold && (first.bold || label || (bodySize && first.size >= bodySize * 1.16)) &&
    (Math.abs(next.x - first.x) <= first.size * 0.65 || Math.abs((next.x + next.end - first.x - first.end) / 2) <= first.size * 0.65) &&
    gap >= first.size * 0.7 && gap <= first.size * (label ? 1.7 : 1.5);
}
function hasGap(upper, lower) { return !upper || !lower || lower.y - upper.y >= Math.max(upper.size, lower.size) * 1.65; }

export async function detectOutline(pdf, signal) {
  const candidates = [], bodySizes = new Map(), edgePages = new Map();
  let lastYield = Date.now();
  for (let pageNumber = 1; pageNumber <= pdf.numPages; pageNumber++) {
    signal.throwIfAborted();
    const page = await pdf.getPage(pageNumber);
    signal.throwIfAborted();
    const content = await page.getTextContent();
    signal.throwIfAborted();
    if (page.getOperatorList) await page.getOperatorList();
    signal.throwIfAborted();
    const { lines, width, height } = pageLines(page, content);
    if (!lines.slice(0, 6).some(line => contents.test(line.text))) {
      const gutter = gutterFor(lines, width, height);
      const pageSizes = new Map();
      let regularCount = 0;
      for (const line of lines) {
        if (atEdge(line, height)) {
          const key = line.text.toLowerCase();
          if (!edgePages.has(key)) edgePages.set(key, new Set());
          edgePages.get(key).add(pageNumber);
        } else if (line.text.length >= 6 && !['chapter', 'numbered'].includes(style(line.text)) && !standalone.test(line.text)) {
          addSize(bodySizes, line);
          if (!line.bold) { addSize(pageSizes, line); regularCount++; }
        }
      }
      const localBodySize = regularCount >= 2 ? dominant(pageSizes) : undefined;
      for (const group of readingGroups(lines, gutter)) {
        let cursor = 0;
        while (cursor < group.length) {
          const first = group[cursor], previous = group[cursor - 1];
          if (!style(first.text) && !standalone.test(first.text)) { cursor++; continue; }
          let title = first.text, last = first, count = 1;
          while (cursor + 1 < group.length && count < 3 && joins(group[cursor + 1], last, first, title, localBodySize)) {
            last = group[++cursor]; title += ' ' + last.text; count++;
          }
          cursor++;
          const headingStyle = style(title);
          if (!headingStyle) continue;
          const isolated = regularCount >= 2 && first.bold && (previous || group[cursor]) && hasGap(previous, first) && hasGap(last, group[cursor]);
          candidates.push({ title, page: pageNumber, headingStyle, size: first.size, localBodySize, isolated, edge: atEdge(first, height) ? first.text.toLowerCase() : null });
        }
      }
    }
    if (Date.now() - lastYield >= 12) { await new Promise(resolve => setTimeout(resolve, 0)); lastYield = Date.now(); }
  }
  signal.throwIfAborted();
  const documentBodySize = dominant(bodySizes);
  return candidates.filter(candidate => {
    if (candidate.edge && edgePages.get(candidate.edge)?.size > 1) return false;
    const size = candidate.localBodySize ?? documentBodySize;
    if (candidate.headingStyle === 'chapter') return true;
    if (candidate.headingStyle === 'numbered') return !size || candidate.size >= size;
    return (size && candidate.size >= Math.max(size + 2, size * 1.16)) || candidate.isolated;
  }).slice(0, 2000).map(({ title, page }) => ({ title, page }));
}
export function thumbnailList(pdf, root, goToPage) {
  const list = document.createElement('div');
  list.className = 'thumbnails';
  const previews = new Set();
  const active = new Map();
  let disposed = false;
  const observer = new IntersectionObserver(entries => {
    for (const { target, isIntersecting } of entries) {
      if (isIntersecting) previews.add(target);
      else {
        previews.delete(target);
        active.get(target)?.cancel?.();
        target.replaceChildren();
      }
    }
    renderNext();
  }, { root, rootMargin: '160px 0px' });

  async function render(preview) {
    try {
      const page = await pdf.getPage(Number(preview.dataset.page));
      if (disposed || !previews.has(preview)) return;
      const canvas = document.createElement('canvas');
      const base = page.getViewport({ scale: 1 });
      const scale = Math.min(142 / base.width, 178 / base.height);
      const dpr = Math.min(2, devicePixelRatio);
      const viewport = page.getViewport({ scale: scale * dpr });
      canvas.width = Math.ceil(viewport.width);
      canvas.height = Math.ceil(viewport.height);
      canvas.style.width = `${viewport.width / dpr}px`;
      const task = page.render({ canvas, viewport });
      active.set(preview, task);
      await task.promise;
      if (!disposed && previews.has(preview)) preview.replaceChildren(canvas);
    } catch (error) {
      if (!disposed && previews.has(preview) && error.name !== 'RenderingCancelledException') preview.textContent = '无法预览';
    } finally {
      active.delete(preview);
      renderNext();
    }
  }

  function renderNext() {
    if (disposed) return;
    for (const preview of previews) {
      if (active.size >= 2) return;
      if (!active.has(preview) && !preview.hasChildNodes()) {
        active.set(preview, null);
        void render(preview);
      }
    }
  }

  const buttons = [];
  for (let page = 1; page <= pdf.numPages; page++) {
    const button = document.createElement('button');
    button.className = 'thumbnail';
    button.dataset.page = page;
    button.setAttribute('aria-label', `第 ${page} 页`);
    const preview = document.createElement('span');
    preview.className = 'thumbnail-preview';
    preview.dataset.page = page;
    preview.setAttribute('aria-hidden', 'true');
    button.append(preview, String(page));
    button.addEventListener('click', () => goToPage(page));
    list.append(button);
    buttons.push(button);
    observer.observe(preview);
  }
  root.append(list);
  return { buttons, dispose() {
    disposed = true;
    observer.disconnect();
    for (const task of active.values()) task?.cancel();
  } };
}
