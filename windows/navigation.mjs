const heading = /^(?:第\s*[一二三四五六七八九十百零〇\d]+\s*[章节篇部卷]|(?:chapter|part|section)\s+(?:\d+|[IVXLCDM]+)\b|\d+(?:[.．]\d+){1,4}(?=\s|[\p{Script=Han}])|\d{1,2}[.、．]\s*\D)/iu;
const namedHeading = /^(?:abstract|introduction|conclusion[s]?|references|bibliography|acknowledg[em]+nts|appendix(?: [A-Z\d])?|摘要|引言|绪论|结论|参考文献|致谢|附录(?:\s*[A-Z一二三四五\d])?)$/iu;

function pageLines(items) {
  const lines = [];
  let line;
  for (const item of items) {
    if (typeof item.str !== 'string') continue;
    const [a, b, c, d, x, y] = item.transform;
    const size = item.height || Math.hypot(c, d) || Math.hypot(a, b);
    if (!line || Math.abs(line.y - y) > Math.max(size * 0.35, 1) || x < line.end - size || x > line.end + size * 5) {
      line = { text: '', y, end: x, size };
      lines.push(line);
    }
    const space = x - line.end > size * 0.19 && !line.text.endsWith(' ') && !item.str.startsWith(' ');
    line.text += (line.text && space ? ' ' : '') + item.str;
    line.end = x + item.width;
    line.size = Math.max(line.size, size);
    if (item.hasEOL) line = null;
  }
  return lines.map(row => ({ ...row, text: row.text.trim().normalize('NFKC') })).filter(row => row.text);
}

export async function detectOutline(pdf, signal) {
  const candidates = [];
  const repeated = new Map();
  for (let page = 1; page <= pdf.numPages; page++) {
    signal.throwIfAborted();
    const pdfPage = await pdf.getPage(page);
    const lines = pageLines((await pdfPage.getTextContent()).items);
    if (lines.slice(0, 5).some(line => /^(?:目录|contents|table of contents)$/i.test(line.text))) continue;
    const sizes = lines.filter(line => line.text.length >= 24).map(line => line.size).sort((a, b) => a - b);
    const bodySize = sizes[Math.floor(sizes.length / 2)];
    for (let index = 0; index < lines.length; index++) {
      const { text, size } = lines[index];
      const atEdge = index < 3 || index >= lines.length - 2;
      if (atEdge) repeated.set(text, (repeated.get(text) ?? 0) + 1);
      if (text.length < 2 || text.length > 100 || /\.{3,}|…{2,}|[。.!?！？,，;；]$/u.test(text)) continue;
      const explicit = heading.test(text) || namedHeading.test(text);
      const larger = bodySize && size >= bodySize * 1.3 && index < 9 && /[\p{L}]/u.test(text);
      if (explicit || larger) candidates.push({ title: text, page, atEdge });
    }
  }
  return candidates.filter(({ title, atEdge }) => !atEdge || (repeated.get(title) ?? 0) < 2)
    .slice(0, 2000).map(({ title, page }) => ({ title, page }));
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
