'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { buildApplicationMenu } = require('../application-menu.cjs');
const { registerPDF } = require('../file-association.cjs');
const flatten = items => items.flatMap(item => [item, ...flatten(item.submenu || [])]);
test('menu dispatches commands and distinguishes duplicate recent names', () => {
  const calls = [];
  const items = flatten(buildApplicationMenu({ command: (...args) => calls.push(args), recent: [
    { id: 'a', name: 'one.pdf', directory: 'C:\\a' }, { id: 'b', name: 'one.pdf', directory: 'C:\\b' },
  ], canUseDocument: true, tabCount: 2, dialogOpen: false }));
  items.find(item => item.label === 'one.pdf — C:\\a').click();
  items.find(item => item.label === '适合宽度').click();
  items.find(item => item.label === '下一个 PDF 标签').click();
  items.find(item => item.label === '添加到 PDF 打开方式').click();
  assert.deepEqual(calls, [['recent', 'a'], ['zoom', 'page-width'], ['switchTab', 1], ['registerPDF']]);
  assert.deepEqual(items.filter(item => /^\d+%$/.test(item.label || '')).map(item => item.label), ['50%', '75%', '100%', '125%', '150%', '200%', '300%', '400%']);
});
test('menu disables document commands and tab switching when unavailable', () => {
  const items = flatten(buildApplicationMenu({ command() {}, recent: [], canUseDocument: false, tabCount: 1, dialogOpen: true }));
  for (const label of ['关闭标签', '在 PDF 中查找…', '放大 PDF', '上一个 PDF 标签', '打开 PDF…']) assert.equal(items.find(item => item.label === label).enabled, false, label);
});
test('registration writes only the per-user app ProgID and OpenWith value', () => {
  const calls = [];
  registerPDF('C:\\Portable Apps\\Morrow Reader.exe', (file, args) => calls.push([file, args]));
  assert.equal(calls.length, 4);
  assert.ok(calls.every(([file, args]) => file === 'reg.exe' && args[0] === 'add' && args[1].startsWith('HKCU\\Software\\Classes\\')));
  assert.ok(calls.some(([, args]) => args.includes('"C:\\Portable Apps\\Morrow Reader.exe" "%1"')));
  assert.ok(calls.some(([, args]) => args[1] === 'HKCU\\Software\\Classes\\.pdf\\OpenWithProgids' && args.includes('MorrowReader.PDF')));
  assert.throws(() => registerPDF('relative.exe', () => {}));
});
