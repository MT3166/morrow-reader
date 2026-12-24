'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { buildApplicationMenu, buildTabContextMenu } = require('../application-menu.cjs');
const { registerPDF, installerAssociationScript, defaultAppsURL } = require('../file-association.cjs');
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

test('the PDF tab menu copies and reveals the clicked file path and closes its tab', () => {
  const filePath = 'C:\\文档 示例\\lecture #1.pdf';
  const calls = [];
  const items = buildTabContextMenu({
    filePath,
    copy: file => calls.push(['copy', file]),
    reveal: file => calls.push(['reveal', file]),
    close: () => calls.push(['close']),
  });
  assert.deepEqual(items.map(item => item.label ?? item.type), ['复制文件路径', '在文件夹中显示', 'separator', '关闭标签']);
  for (const item of items) item.click?.();
  assert.deepEqual(calls, [['copy', filePath], ['reveal', filePath], ['close']]);
});

test('the built-in sample tab menu only offers closing the tab', () => {
  const items = buildTabContextMenu({ close() {} });
  assert.deepEqual(items.map(item => item.label), ['关闭标签']);
});

test('registration makes the reader selectable in Open With and Default Apps', () => {
  const calls = [];
  registerPDF('C:\\Portable Apps\\MorrowReader.exe', (file, args) => calls.push([file, args]));
  const writes = new Map(calls.filter(([file]) => file === 'reg.exe').map(([, args]) => [
    args[1] + '|' + (args.includes('/v') ? args[args.indexOf('/v') + 1] : ''),
    args.includes('/d') ? args[args.indexOf('/d') + 1] : null,
  ]));
  const classes = 'HKCU\\Software\\Classes\\';
  const command = '"C:\\Portable Apps\\MorrowReader.exe" "%1"';
  assert.equal(writes.get(classes + 'MorrowReader.PDF\\shell\\open\\command|'), command);
  assert.equal(writes.get(classes + 'Applications\\MorrowReader.exe\\shell\\open\\command|'), command);
  assert.ok(writes.has(classes + '.pdf\\OpenWithProgids|MorrowReader.PDF'));
  assert.ok(writes.has(classes + 'Applications\\MorrowReader.exe\\SupportedTypes|.pdf'));
  const capabilities = writes.get('HKCU\\Software\\RegisteredApplications|Morrow Reader');
  assert.equal(writes.get('HKCU\\' + capabilities + '\\FileAssociations|.pdf'), 'MorrowReader.PDF');
  assert.ok(writes.get('HKCU\\' + capabilities + '|ApplicationDescription'));
  assert.ok([...writes.keys()].every(key => key.startsWith('HKCU\\') && !key.includes('UserChoice')));
  assert.ok(!writes.has(classes + '.pdf|'));
  assert.equal(defaultAppsURL, 'ms-settings:defaultapps?registeredAppUser=Morrow%20Reader');
  assert.throws(() => registerPDF('relative.exe', () => {}));
});

test('the installer registers the reader and has matching uninstall cleanup', () => {
  const script = installerAssociationScript();
  assert.ok(script.includes('!macro customInstall'));
  assert.ok(script.includes('!macro customUnInstall'));
  assert.ok(script.includes('WriteRegStr HKCU "Software\\RegisteredApplications" "Morrow Reader"'));
  assert.ok(script.includes('DeleteRegValue HKCU "Software\\Classes\\.pdf\\OpenWithProgids" "MorrowReader.PDF"'));
  assert.ok(script.includes('SHChangeNotify'));
  assert.ok(script.includes('$INSTDIR\\'));
  assert.doesNotMatch(script, /UserChoice|WriteRegStr HKCU "Software\\Classes\\\.pdf"/i);
});
