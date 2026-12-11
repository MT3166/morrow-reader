const { test } = require('node:test');
const assert = require('node:assert/strict');

const body = 'The findings concern an independent series of observations at this location.';
function line(text, size, y, x = 56, bold = false) { return { text, size, y, x, bold }; }
function document(pages) {
  return { numPages: pages.length, async getPage(n) { return {
    view: [0, 0, 612, 792], rotate: 0,
    async getTextContent() { return { styles: { regular: { fontFamily: 'Helvetica' }, bold: { fontFamily: 'Helvetica-Bold' } }, items: pages[n - 1].map(l => ({ str: l.text, transform: [l.size, 0, 0, l.size, l.x, l.y], width: (/\s{3,}/.test(l.text) ? 500 : Math.min(l.text.length * l.size * 0.45, 240)), height: l.size, fontName: l.bold ? 'bold' : 'regular', hasEOL: true })) }; }
  }; } };
}
async function detect(pages) { const { detectOutline } = await import('../navigation.mjs'); return detectOutline(document(pages), new AbortController().signal); }

test('joins standalone and wrapped headings and preserves full-width numbering', async () => {
  const result = await detect([
    [line('Chapter II', 18, 700, 56, true), line('Building the Reading', 18, 674, 56, true), line('Environment', 18, 649, 56, true), line(body, 12, 606), line(body, 12, 591)],
    [line('２．１　复杂版式', 12, 700, 56, true), line(body, 12, 670), line(body, 12, 655)],
    [line('2.2', 14, 700), line('Reading in context', 14, 678), line(body, 12, 645), line(body, 12, 630)],
    [line('Chapter 3 Close Reading', 12, 700), line('We begin by looking at the first example', 12, 683), line(body, 12, 668), line(body, 12, 653)]
  ]);
  assert.deepEqual(result.map(x => x.title), ['Chapter II Building the Reading Environment', '2.1 复杂版式', '2.2 Reading in context', 'Chapter 3 Close Reading']);
});

test('reads columns in order and rejects captions and non-isolated bold text', async () => {
  const left = 'The notes and relevant details are set out below.';
  const right = 'There is a second column with a different subject.';
  const result = await detect([[
    line('1 Methods', 11, 704, 56, true), line('3 Interpretation', 11, 704, 322, true),
    line(left, 11, 675), line(right, 11, 675, 322), line('Important detail', 11, 660, 56, true), line(right, 11, 660, 322),
    line(left, 11, 645), line(right, 11, 645, 322), line('Sources and Materials', 11, 602, 56, true), line('4 Implications', 11, 602, 322, true),
    line(left, 11, 574), line(right, 11, 574, 322), line('Figure 2. Equipment', 11, 529, 56, true), line(right, 11, 529, 322), line(left, 11, 500), line(right, 11, 500, 322)
  ]]);
  assert.deepEqual(result.map(x => x.title), ['1 Methods', 'Sources and Materials', '3 Interpretation', '4 Implications']);
});

test('uses page body typography and excludes contents and repeating edge headings', async () => {
  const result = await detect([
    [line('Contents', 26, 716), line('Chapter 1 Setup ........ 2', 12, 680)],
    [line('Research notes', 18, 762), line('Chapter 1 Setup', 12, 680), line(body, 10, 645), line(body, 10, 625)],
    [line('Research notes', 18, 762), line('Field Observations', 17, 704), line('Weather conditions remained stable', 14, 669), line('The measurements were taken twice', 14, 649), line('Personnel arrived in the midmorning', 14, 629)]
  ]);
  assert.deepEqual(result.map(x => x.title), ['Chapter 1 Setup', 'Field Observations']);
});

test('splits two columns merged into text items', async () => {
  const result = await detect([[
    line('1 Methods                         3 Interpretation', 11, 704, 56, true),
    line('The notes describe the procedure.              The observations describe results.', 11, 675),
    line('Further details follow below.                 Other details follow below.', 11, 645),
    line('Sources and Materials                         4 Implications', 11, 602, 56, true),
    line('More notes describe the procedure.            More observations describe results.', 11, 574),
    line('Final details follow below.                   Final results follow below.', 11, 545)
  ]]);
  assert.deepEqual(result.map(x => x.title), ['1 Methods', 'Sources and Materials', '3 Interpretation', '4 Implications']);
});



test('detects bold headings from a PDF parsed by PDF.js', async () => {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>',
  ];
  const stream = 'BT /F2 11 Tf 56 700 Td (Sources and Materials) Tj ET\nBT /F1 11 Tf 56 665 Td (The notes describe the procedure and its findings.) Tj ET\nBT /F1 11 Tf 56 650 Td (More notes describe the procedure and its findings.) Tj ET';
  objects.push(`<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream`);
  let data = '%PDF-1.4\n';
  const offsets = [0];
  for (const [index, object] of objects.entries()) { offsets.push(Buffer.byteLength(data)); data += `${index + 1} 0 obj\n${object}\nendobj\n`; }
  const xref = Buffer.byteLength(data);
  data += `xref\n0 ${offsets.length}\n0000000000 65535 f \n${offsets.slice(1).map(offset => `${String(offset).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF`;
  const pdfjs = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const pdf = await pdfjs.getDocument({ data: new Uint8Array(Buffer.from(data)), useSystemFonts: true }).promise;
  const { detectOutline } = await import('../navigation.mjs');
  assert.deepEqual(await detectOutline(pdf, new AbortController().signal), [{ title: 'Sources and Materials', page: 1 }]);
  await pdf.cleanup();
});





test('honors cancellation while reading a page', async () => {
  const controller = new AbortController();
  const pdf = { numPages: 1, async getPage() { controller.abort(); return {}; } };
  const { detectOutline } = await import('../navigation.mjs');
  await assert.rejects(detectOutline(pdf, controller.signal), { name: 'AbortError' });
});

test('handles page bounds with a nonzero origin', async () => {
  const pdf = document([[line('Chapter 1 Setup', 12, 780, 156), line(body, 12, 745, 156), line(body, 12, 725, 156)]]);
  const getPage = pdf.getPage;
  pdf.getPage = async number => ({ ...await getPage(number), view: [100, 100, 712, 892] });
  const { detectOutline } = await import('../navigation.mjs');
  assert.deepEqual(await detectOutline(pdf, new AbortController().signal), [{ title: 'Chapter 1 Setup', page: 1 }]);
});

test('reads rotated pages in PDF coordinate order', async () => {
  const pdf = document([[line('Chapter 1 Setup', 12, 700), line(body, 12, 665), line(body, 12, 645)]]);
  const getPage = pdf.getPage;
  pdf.getPage = async number => ({ ...await getPage(number), rotate: 90, getViewport({ rotation }) {
    if (rotation === 0) return { width: 612, height: 792, convertToViewportPoint: (x, y) => [x, 792 - y] };
    return { width: 792, height: 612, convertToViewportPoint: (x, y) => [y, x] };
  } });
  const { detectOutline } = await import('../navigation.mjs');
  assert.deepEqual(await detectOutline(pdf, new AbortController().signal), [{ title: 'Chapter 1 Setup', page: 1 }]);
});
