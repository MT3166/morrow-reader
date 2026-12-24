const test = require('node:test');
const assert = require('node:assert/strict');
const { PageTranslation } = require('../page-translation.mjs');

const tick = () => new Promise(resolve => setImmediate(resolve));
function fixture() {
  const calls = [];
  const updates = [];
  const controller = new PageTranslation({
    readPage: async (document, page) => document.pages[page] || [],
    splitText: blocks => blocks,
    translate: (provider, direction, text, signal, progress) => new Promise(resolve => {
      calls.push({ provider, text, signal, progress, resolve });
    }),
    onUpdate: status => updates.push(status),
  });
  return { controller, calls, updates };
}
const options = (document, page, extra = {}) => ({ document, page, providers: [{ id: 'a', maximumLength: 100 }, { id: 'b', maximumLength: 100 }], direction: 'en', prefetch: false, ...extra });

test('translates both visible pages, reuses work across a boundary and skips offscreen pages', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 3, pages: { 1: [{ text: 'one' }], 2: [{ text: 'two' }], 3: [{ text: 'three' }] } };
  controller.focus(options(document, 1, { visible: [1, 2] }));
  await tick();
  assert.deepEqual(calls.map(call => call.text), ['one', 'two']);
  const next = options(document, 2, { visible: [1, 2] });
  controller.pauseForFocus(next);
  controller.focus(next);
  assert.ok(calls.every(call => !call.signal.aborted));
  calls[0].resolve({ value: 'ONE' });
  calls[1].resolve({ value: 'TWO' });
  await tick();
  assert.equal(updates.at(-1).blocks[0].translation, 'TWO');
  assert.equal(updates.at(-1).neighbors[0].blocks[0].translation, 'ONE');
  assert.equal(calls.length, 2);
});

test('partial translations remain unfinished and canceled updates cannot replace a new page', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 2, pages: { 1: [{ text: 'one' }], 2: [{ text: 'two' }] } };
  controller.focus(options(document, 1));
  await tick();
  calls[0].progress('部分');
  assert.equal(updates.at(-1).blocks[0].partial, '部分');
  assert.equal(updates.at(-1).done, 0);
  controller.focus(options(document, 2));
  await tick();
  calls[0].progress('旧页');
  calls[0].resolve({ value: '旧页' });
  calls[1].resolve({ error: 'interrupted', partial: '新页' });
  await tick();
  assert.equal(updates.at(-1).phase, 'error');
  assert.equal(updates.at(-1).blocks[0].partial, '新页');
  controller.retry();
  await tick();
  calls[2].resolve({ value: '完整' });
  await tick();
  assert.equal(updates.at(-1).blocks[0].translation, '完整');
  assert.equal(updates.at(-1).blocks[0].partial, undefined);
});

test('limits concurrency per provider and preserves block order', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 1, pages: { 1: ['one', 'two', 'three'].map(text => ({ text, kind: 'text' })) } };
  controller.focus(options(document, 1));
  await tick();
  assert.equal(calls.length, 2);
  assert.notEqual(calls[0].provider, calls[1].provider);
  calls[1].resolve({ value: 'TWO' });
  await tick();
  assert.equal(calls.length, 3);
  calls[2].resolve({ value: 'THREE' });
  calls[0].resolve({ value: 'ONE' });
  await tick();
  assert.deepEqual(updates.at(-1).blocks.map(block => block.translation), ['ONE', 'TWO', 'THREE']);
  assert.equal(updates.at(-1).phase, 'ready');
});

test('reuses next-page prefetch when it becomes focused', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 2, pages: { 1: [{ text: 'first', kind: 'text' }], 2: [{ text: 'second', kind: 'text' }] } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  calls[0].resolve({ value: 'FIRST' });
  await tick();
  assert.equal(calls.length, 2);
  controller.focus(options(document, 2, { prefetch: true }));
  assert.equal(calls[1].signal.aborted, false);
  calls[1].resolve({ value: 'SECOND' });
  await tick();
  assert.equal(calls.length, 2);
  assert.equal(updates.at(-1).blocks[0].translation, 'SECOND');
});

test('retry translates only failed chunks and stop aborts outstanding work', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 1, pages: { 1: [{ text: 'one', kind: 'text' }, { text: 'two', kind: 'text' }] } };
  controller.focus(options(document, 1));
  await tick();
  calls[0].resolve({ value: 'ONE' });
  calls[1].resolve({ error: 'offline' });
  await tick();
  assert.equal(updates.at(-1).phase, 'error');
  controller.retry();
  await tick();
  assert.equal(calls.length, 3);
  assert.equal(calls[2].text, 'two');
  controller.stop();
  assert.equal(calls[2].signal.aborted, true);
});

test('repeated focus preserves prefetch and stale pages cannot publish', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 3, pages: { 1: [{ text: 'one', kind: 'text' }], 2: [{ text: 'two', kind: 'text' }], 3: [{ text: 'three', kind: 'text' }] } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  calls[0].resolve({ value: 'ONE' });
  await tick();
  controller.focus(options(document, 1, { prefetch: true }));
  assert.equal(calls[1].signal.aborted, false);
  controller.focus(options(document, 3));
  assert.equal(calls[1].signal.aborted, true);
  calls[1].resolve({ value: 'STALE' });
  await tick();
  assert.equal(updates.at(-1).page, 3);
});

test('suspends new work immediately but keeps a prefetched page being promoted', async () => {
  const { controller, calls } = fixture();
  const blocks = (...texts) => texts.map(text => ({ text, kind: 'paragraph' }));
  const document = { numPages: 3, pages: { 1: blocks('one'), 2: blocks('two', 'three', 'four'), 3: blocks('five') } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  calls[0].resolve({ value: 'ONE' });
  await tick();
  controller.pauseForFocus(options(document, 2));
  assert.equal(calls.length, 3);
  assert.equal(calls[1].signal.aborted, false);
  calls[1].resolve({ value: 'TWO' });
  await tick();
  assert.equal(calls.length, 3);
  controller.pauseForFocus(options(document, 3));
  assert.equal(calls[2].signal.aborted, true);
});

test('uses idle provider for next page while foreground work remains active', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 2, pages: { 1: [{ text: 'slow' }, { text: 'fast' }], 2: [{ text: 'next' }] } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  calls[1].resolve({ value: 'FAST' });
  await tick();
  assert.equal(calls.length, 3);
  assert.equal(calls[2].text, 'next');
  assert.equal(calls[2].provider, calls[1].provider);
  assert.equal(updates.at(-1).phase, 'translating');
  assert.deepEqual(updates.at(-1).prefetch, { page: 2, phase: 'translating', done: 0, total: 1 });
  calls[2].resolve({ value: 'NEXT' });
  await tick();
  assert.deepEqual(updates.at(-1).prefetch, { page: 2, phase: 'ready', done: 1, total: 1 });
  controller.focus(options(document, 2));
  calls[0].resolve({ value: 'SLOW' });
  await tick();
  assert.equal(calls.length, 3);
  assert.equal(updates.at(-1).blocks[0].translation, 'NEXT');
});

test('foreground retry preempts prefetch and resumes after aborted calls settle', async () => {
  const { controller, calls } = fixture();
  const document = { numPages: 2, pages: { 1: [{ text: 'failed' }, { text: 'slow' }], 2: [{ text: 'next' }] } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  calls[0].resolve({ error: 'offline' });
  await tick();
  assert.equal(calls[2].text, 'next');
  controller.retry();
  assert.equal(calls[2].signal.aborted, true);
  calls[2].resolve({ value: 'stale' });
  await tick();
  assert.equal(calls[3].text, 'failed');
  calls[3].resolve({ value: 'OK' });
  calls[1].resolve({ value: 'SLOW' });
  await tick();
  assert.equal(calls[4].text, 'next');
});

test('disabling prefetch cancels active next-page work and clears progress', async () => {
  const { controller, calls, updates } = fixture();
  const document = { numPages: 2, pages: { 1: [{ text: 'one' }], 2: [{ text: 'two' }] } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  assert.equal(calls[1].text, 'two');
  controller.focus(options(document, 1));
  assert.equal(calls[1].signal.aborted, true);
  assert.equal(updates.at(-1).prefetch, null);
});

test('retries the current page in a free slot while the next page continues', async () => {
  const { controller, calls } = fixture();
  const document = { numPages: 2, pages: { 1: [{ text: 'failed' }, { text: 'slow' }], 2: [{ text: 'next' }] } };
  controller.focus(options(document, 1, { prefetch: true }));
  await tick();
  calls[0].resolve({ error: 'offline' });
  await tick();
  calls[1].resolve({ value: 'SLOW' });
  await tick();
  controller.retry();
  await tick();
  assert.equal(calls[2].signal.aborted, false);
  assert.equal(calls[3].text, 'failed');
  assert.notEqual(calls[3].provider, calls[2].provider);
  controller.stop();
});
