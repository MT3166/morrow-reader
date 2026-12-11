const cjk = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u;
const tokens = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]|[^\s\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]+|\s+/gu;
export const lineHeight = 1.2;

export function textPaintingFilter(ops) {
  const text = new Set([ops.showText, ops.showSpacedText, ops.nextLineShowText, ops.nextLineSetSpacingShowText]);
  return (index, list) => !text.has(list.fnArray[index]);
}

export function fitTranslation(text, box, fontSize, measure) {
  const paragraphs = text.trim().split(/\r?\n/u).map(line => line.match(tokens) ?? []);
  if (!text.trim() || box.width <= 0 || box.height <= 0 || fontSize < 6) return null;
  const minimum = Math.max(6, fontSize * 0.72);
  for (let size = fontSize; size >= minimum; size -= 0.5) {
    const lines = [];
    for (const paragraph of paragraphs) {
      let line = '';
      for (const token of paragraph) {
        if (line && token.trim() && measure(line + token, size) > box.width) {
          lines.push(line.trimEnd());
          line = '';
        }
        line += line ? token : token.trimStart();
      }
      lines.push(line.trimEnd());
    }
    if (lines.length * size * lineHeight <= box.height + 0.01 && lines.every(line => measure(line, size) <= box.width)) {
      return { lines, fontSize: size };
    }
  }
  return null;
}

export function layoutTranslations(blocks) {
  const groups = new Map();
  let unsupported = 0;
  for (const block of blocks) {
    if (!block.layout) {
      if (block.translation) unsupported++;
      continue;
    }
    const group = groups.get(block.layout.id) ?? [];
    group.push(block);
    groups.set(block.layout.id, group);
  }
  const translated = [];
  for (const group of groups.values()) {
    if (!group.every(block => block.translation)) continue;
    const { layout, kind } = group[0];
    let text = '';
    for (const part of group.map(block => block.translation.trim())) {
      if (text && !(cjk.test(text.at(-1)) && cjk.test(part[0]))) text += ' ';
      text += part;
    }
    translated.push({ layout, text, ...(kind ? { kind } : {}) });
  }
  return { translated, unsupported };
}

export function originalInk(original, background) {
  let strongest = 0;
  let color = null;
  for (let index = 0; index < original.length; index += 4) {
    if (original[index + 3] < 128) continue;
    const difference = Math.abs(original[index] - background[index]) +
      Math.abs(original[index + 1] - background[index + 1]) + Math.abs(original[index + 2] - background[index + 2]);
    if (difference <= strongest || difference < 42) continue;
    strongest = difference;
    color = `rgb(${original[index]} ${original[index + 1]} ${original[index + 2]})`;
  }
  return color;
}

export class LayoutPage {
  constructor({ frame, canvas, layer, filter, onStatus }) {
    Object.assign(this, { frame, canvas, layer, filter, onStatus });
    this.overlays = new Map();
    this.clear();
  }

  clear() {
    this.page = null;
    this.blocks = [];
    this.renderTasks?.forEach(task => task.cancel());
    this.renderTasks = [];
    this.canvases = null;
    this.overlays.clear();
    this.layer.replaceChildren();
    this.canvas.hidden = true;
    this.canvas.width = 1;
    this.canvas.height = 1;
    this.frame.hidden = true;
  }

  async open(pdf, pageNumber) {
    this.clear();
    const page = this.page = { pdf, pageNumber };
    this.onStatus('loading');
    try {
      const pdfPage = await pdf.getPage(pageNumber);
      if (this.page !== page) return;
      const viewport = pdfPage.getViewport({ scale: 1 });
      const { width, height } = viewport;
      const scale = Math.min(2, 2400 / Math.max(width, height));
      const renderViewport = pdfPage.getViewport({ scale });
      const [original, background] = [document.createElement('canvas'), document.createElement('canvas')];
      for (const canvas of [original, background]) {
        canvas.width = Math.ceil(renderViewport.width);
        canvas.height = Math.ceil(renderViewport.height);
      }
      this.renderTasks = [
        pdfPage.render({ canvasContext: original.getContext('2d', { willReadFrequently: true }), viewport: renderViewport }),
        pdfPage.render({ canvasContext: background.getContext('2d', { willReadFrequently: true }), viewport: renderViewport, operationsFilter: this.filter }),
      ];
      await Promise.all(this.renderTasks.map(task => task.promise));
      if (this.page !== page) return;
      this.renderTasks = [];
      this.frame.style.aspectRatio = `${width} / ${height}`;
      this.canvas.width = original.width;
      this.canvas.height = original.height;
      this.canvases = { original, background, width, height, scale, ink: new Map() };
      this.frame.hidden = false;
      this.canvas.hidden = false;
      this.update(this.blocks);
    } catch {
      if (this.page !== page) return;
      this.clear();
      this.page = page;
      this.onStatus('error');
    }
  }

  update(blocks) {
    this.blocks = blocks;
    if (!this.canvases) return;
    const { original, background, width, height, scale, ink } = this.canvases;
    const { translated, unsupported } = layoutTranslations(blocks);
    const signature = JSON.stringify([unsupported, translated.map(({ layout, text }) => [layout.id, text])]);
    if (this.canvases.signature === signature) return;
    this.canvases.signature = signature;
    const context = this.canvas.getContext('2d');
    const shown = new Set();
    let omitted = unsupported;
    const fontFamily = '"Segoe UI", "Microsoft YaHei UI", sans-serif';
    context.drawImage(original, 0, 0);
    for (const { layout, text, kind } of translated) {
      const { id, box, erase, eraseRects, fontSize } = layout;
      const weight = kind === 'heading' ? 700 : 400;
      const fit = fitTranslation(text, box, fontSize, (line, size) => {
        context.font = `${weight} ${size}px ${fontFamily}`;
        return context.measureText(line).width;
      });
      if (!fit) { omitted++; continue; }
      const regions = (eraseRects ?? [erase]).map(rect => {
        const x = Math.max(0, Math.floor(rect.x * scale));
        const y = Math.max(0, Math.floor(rect.y * scale));
        const w = Math.min(background.width, Math.ceil((rect.x + rect.width) * scale)) - x;
        const h = Math.min(background.height, Math.ceil((rect.y + rect.height) * scale)) - y;
        return [x, y, w, h];
      }).filter(([, , w, h]) => w > 0 && h > 0);
      if (!ink.has(id)) {
        const [x, y, w, h] = regions[0] ?? [];
        ink.set(id, regions.length ? originalInk(original.getContext('2d').getImageData(x, y, w, h).data,
          background.getContext('2d').getImageData(x, y, w, h).data) : null);
      }
      const color = ink.get(id);
      if (!color) { omitted++; continue; }
      for (const [x, y, w, h] of regions) context.drawImage(background, x, y, w, h, x, y, w, h);
      shown.add(id);
      let overlay = this.overlays.get(id);
      if (!overlay) {
        overlay = document.createElement(kind === 'heading' ? 'h4' : 'p');
        overlay.className = 'page-layout-text';
        overlay.dir = 'auto';
        this.overlays.set(id, overlay);
        this.layer.append(overlay);
      }
      overlay.style.left = `${box.x / width * 100}%`;
      overlay.style.top = `${box.y / height * 100}%`;
      overlay.style.width = `${box.width / width * 100}%`;
      overlay.style.height = `${box.height / height * 100}%`;
      overlay.style.fontSize = `${fit.fontSize / width * 100}cqw`;
      overlay.style.fontFamily = fontFamily;
      overlay.style.fontWeight = weight;
      overlay.style.color = color;
      const fitted = fit.lines.join('\n');
      if (overlay.textContent !== fitted) overlay.textContent = fitted;
    }
    for (const [id, overlay] of this.overlays) {
      if (!shown.has(id)) { overlay.remove(); this.overlays.delete(id); }
    }
    this.onStatus(omitted ? 'partial' : 'ready');
  }
}
