const { test } = require('node:test');
const assert = require('node:assert/strict');
const load = () => import('../page-text.mjs');
const item = (str, x, y, width, size = 10, extra = {}) => ({ str, width, height: size, transform: [size, 0, 0, size, x, y], ...extra });
const pdfWith = items => ({ getPage: async number => {
  assert.equal(number, 2);
  return { getTextContent: async () => ({ items }), getViewport: () => ({ width: 600, height: 800 }) };
} });
test('assembles lines and paragraphs from positioned PDF.js text items', async () => {
  const { readPageText } = await load();
  const blocks = await readPageText(pdfWith([
    item('Title', 50, 740, 45, 18, { hasEOL: true }),
    item('Hello', 50, 700, 25), item('world.', 78, 700, 30, 10, { hasEOL: true }),
    item('Second line.', 50, 688, 60, 10, { hasEOL: true }),
    item('Next paragraph.', 50, 660, 75, 10, { hasEOL: true }),
  ]), 2);
  assert.deepEqual(blocks, [
    { text: 'Title', kind: 'heading' },
    { text: 'Hello world. Second line.', kind: 'paragraph' },
    { text: 'Next paragraph.', kind: 'paragraph' },
  ]);
});
test('reads clear two-column pages down each column and joins CJK text', async () => {
  const { readPageText } = await load();
  const blocks = await readPageText(pdfWith([
    item('左边', 40, 700, 20), item('文字', 60, 700, 20, 10, { hasEOL: true }),
    item('右一', 340, 700, 20, 10, { hasEOL: true }),
    item('左二', 40, 680, 20, 10, { hasEOL: true }),
    item('右二', 340, 680, 20, 10, { hasEOL: true }),
  ]), 2);
  assert.deepEqual(blocks.map(block => block.text), ['左边文字', '左二', '右一', '右二']);
});
test('returns an empty list for a page with no text', async () => {
  const { readPageText } = await load();
  assert.deepEqual(await readPageText(pdfWith([{ str: '', transform: [1, 0, 0, 1, 0, 0] }]), 2), []);
});

test('keeps each body column together between full-width headings and footers', async () => {
  const { readPageText } = await load();
  const blocks = await readPageText(pdfWith([
    item('Full-width heading', 40, 760, 490, 18),
    item('Left first', 40, 700, 140), item('Right first', 330, 700, 180),
    item('Left second', 40, 670, 140), item('Right second', 330, 670, 180),
    item('Full-width footer', 40, 40, 490),
  ]), 2);
  assert.deepEqual(blocks.map(block => block.text), [
    'Full-width heading', 'Left first', 'Left second', 'Right first', 'Right second', 'Full-width footer',
  ]);
});
test('splits without losing characters or splitting surrogate pairs', async () => {
  const { splitPageText } = await load();
  const text = 'One sentence. Two 😀 words and more.';
  const chunks = splitPageText([{ text, kind: 'paragraph' }], 12);
  assert.equal(chunks.map(chunk => chunk.text).join(''), text);
  assert.ok(chunks.every(chunk => chunk.kind === 'paragraph' && chunk.text.length <= 12));
  assert.ok(chunks.every(chunk => !/^[\uDC00-\uDFFF]|[\uD800-\uDBFF]$/u.test(chunk.text)));
  assert.throws(() => splitPageText([{ text: '😀', kind: 'paragraph' }], 1), RangeError);
});

test('extracts requested page from a real PDF.js document', async () => {
  const { getDocument } = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const { readPageText } = await load();
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F1 5 0 R >> >> /Contents 6 0 R >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F1 5 0 R >> >> /Contents 7 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length 44 >>\nstream\nBT /F1 12 Tf 50 700 Td (First page) Tj ET\nendstream',
    '<< /Length 45 >>\nstream\nBT /F1 12 Tf 50 700 Td (Second page) Tj ET\nendstream',
  ];
  let source = '%PDF-1.4\n';
  const offsets = [0];
  for (const [index, object] of objects.entries()) {
    offsets.push(Buffer.byteLength(source));
    source += `${index + 1} 0 obj\n${object}\nendobj\n`;
  }
  const xref = Buffer.byteLength(source);
  source += `xref\n0 ${offsets.length}\n0000000000 65535 f \n`;
  for (const offset of offsets.slice(1)) source += `${String(offset).padStart(10, '0')} 00000 n \n`;
  source += `trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  const loadingTask = getDocument({ data: new Uint8Array(Buffer.from(source)), useSystemFonts: true });
  const document = await loadingTask.promise;
  try {
    const blocks = await readPageText(document, 2);
    assert.equal(blocks[0].text, 'Second page');
    assert.equal(blocks[0].kind, 'paragraph');
    assert.ok(blocks[0].layout.erase.width > 0);
    assert.equal(blocks[0].layout.eraseRects.length, 1);
  } finally {
    await loadingTask.destroy();
  }
});


test('exposes viewport geometry for separate same-row blocks and preserves it in chunks', async () => {
  const { readPageText, splitPageText } = await load();
  const pdf = { getPage: async () => ({
    getTextContent: async () => ({ items: [item('Left words here', 50, 700, 80), item('Right words here', 300, 700, 90)] }),
    getViewport: () => ({ width: 600, height: 800, transform: [1, 0, 0, -1, 0, 800] }),
  }) };
  const blocks = await readPageText(pdf, 1);
  assert.equal(blocks.length, 2);
  assert.deepEqual(blocks[0].layout, { id: 0, erase: { x: 50, y: 92, width: 80, height: 10 }, box: { x: 50, y: 92, width: 80, height: 10 }, fontSize: 10, eraseRects: [{ x: 50, y: 92, width: 80, height: 10 }] });
  assert.equal(blocks[1].layout.id, 1);
  assert.ok(blocks[0].layout.box.x + blocks[0].layout.box.width < blocks[1].layout.box.x);
  const chunks = splitPageText(blocks, 6);
  assert.equal(chunks.filter(chunk => chunk.layout.id === 0).map(chunk => chunk.text).join(''), blocks[0].text);
  assert.ok(chunks.every(chunk => chunk.layout === blocks[chunk.layout.id].layout));
});

test('unions line geometry and omits it for rotated text', async () => {
  const { readPageText } = await load();
  const pdf = { getPage: async () => ({
    getTextContent: async () => ({ items: [item('First line', 50, 700, 60), item('Second line', 50, 688, 70), item('Rotated', 250, 600, 40, 10, { transform: [0, 10, -10, 0, 250, 600] })] }),
    getViewport: () => ({ width: 600, height: 800, transform: [1, 0, 0, -1, 0, 800] }),
  }) };
  const blocks = await readPageText(pdf, 1);
  assert.deepEqual(blocks[0].layout.erase, { x: 50, y: 92, width: 70, height: 22 });
  assert.equal(blocks[1].layout, undefined);
});
