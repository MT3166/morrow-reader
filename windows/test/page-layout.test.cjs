const { test } = require('node:test');
const assert = require('node:assert/strict');
const { fitTranslation, layoutTranslations, textPaintingFilter, originalInk } = require('../page-layout.mjs');

const measure = (text, size) => [...text].length * size;

test('fits CJK lines into the original box and leaves long translations to the reflow view', () => {
  assert.deepEqual(fitTranslation('阅读一页文字', { width: 30, height: 24 }, 10, measure), {
    lines: ['阅读一', '页文字'], fontSize: 10,
  });
  assert.equal(fitTranslation('A long translation that cannot fit', { width: 30, height: 11 }, 10, measure), null);
});

test('reconstructs a paragraph once all translation chunks arrive', () => {
  const layout = { id: 2, box: { x: 10, y: 20, width: 30, height: 24 }, fontSize: 10 };
  const first = { layout, translation: 'Read' };
  assert.deepEqual(layoutTranslations([first, { layout }]), { translated: [], unsupported: 0 });
  assert.deepEqual(layoutTranslations([first, { layout, translation: 'this.' }, { translation: 'out of flow' }]), {
    translated: [{ layout, text: 'Read this.' }], unsupported: 1,
  });
  assert.equal(layoutTranslations([{ layout, translation: '阅读' }, { layout, translation: '一页' }]).translated[0].text, '阅读一页');
});

test('removes text painting while preserving PDF pictures, vector fills and state operations', () => {
  const ops = { showText: 44, showSpacedText: 45, nextLineShowText: 46, nextLineSetSpacingShowText: 47 };
  const list = { fnArray: [1, 10, 37, 44, 45, 46, 47, 22, 85, 11] };
  assert.deepEqual(list.fnArray.filter((_, index) => textPaintingFilter(ops)(index, list)), [1, 10, 37, 22, 85, 11]);
});

test('keeps a light or colored foreground when the PDF paints text over a dark background', () => {
  const background = [18, 28, 40, 255, 18, 28, 40, 255, 18, 28, 40, 255];
  const original = [18, 28, 40, 255, 120, 130, 138, 255, 218, 232, 247, 255];
  assert.equal(originalInk(original, background), 'rgb(218 232 247)');
  assert.equal(originalInk(background, background), null);
});
