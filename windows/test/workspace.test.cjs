const assert = require('node:assert/strict');
const { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const { test } = require('node:test');
const { Workspace } = require('../workspace.cjs');

function fixture(t) {
  const directory = realpathSync.native(mkdtempSync(join(tmpdir(), 'morrow-workspace-')));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const file = name => {
    const path = join(directory, `${name}.pdf`);
    mkdirSync(join(path, '..'), { recursive: true });
    writeFileSync(path, '%PDF-test');
    return path;
  };
  return { file, state: join(directory, 'workspace.json') };
}

test('restores tab order, active file, PDF coordinates, zoom, and recent files', async t => {
  const { file, state } = fixture(t);
  const first = file('first');
  const second = file('second');
  const workspace = new Workspace(state);
  const [a, b] = await workspace.open([first, second, first]);
  workspace.setSession([a.id, b.id], b.id);
  workspace.recordOpened(a.id);
  workspace.recordOpened(b.id);
  workspace.setView(a.id, { page: 3, left: 10, top: 165, zoom: '1.5' });
  workspace.setView(b.id, { page: 8, left: 4, top: 77, zoom: 'page-width' });
  workspace.flush();
  const restored = await new Workspace(state).restore();
  assert.deepEqual(restored.tabs.map(file => file.id), [a.id, b.id]);
  assert.equal(restored.active, b.id);
  assert.deepEqual(restored.tabs[0].view, { page: 3, left: 10, top: 165, zoom: '1.5' });
  assert.equal(restored.tabs[1].view.zoom, 'page-width');
  assert.deepEqual(restored.recent.map(file => file.id), [b.id, a.id]);
});

test('keeps the folders of same-named PDFs available in restored tabs and recent files', async t => {
  const { file, state } = fixture(t);
  const first = file(join('drafts', 'report'));
  const second = file(join('final', 'report'));
  const workspace = new Workspace(state);
  const [draft, final] = await workspace.open([first, second]);
  workspace.setSession([draft.id, final.id], final.id);
  workspace.recordOpened(draft.id);
  workspace.recordOpened(final.id);
  workspace.flush();

  const restarted = new Workspace(state);
  const { tabs, recent } = await restarted.restore();
  const labels = files => files.map(({ name, directory }) => [name, directory]);
  const draftLabel = ['report.pdf', join(first, '..')];
  const finalLabel = ['report.pdf', join(second, '..')];
  assert.deepEqual(labels(tabs), [draftLabel, finalLabel]);
  assert.deepEqual(labels(recent), [finalLabel, draftLabel]);
  assert.equal((await restarted.reopen(recent[1].id)).id, draft.id);
});

test('introduces the sample until a real file session has been created', async t => {
  const { file, state } = fixture(t);
  const workspace = new Workspace(state);
  const sampleFile = file('sample');
  const [sample] = await workspace.open([sampleFile]);
  assert.equal((await workspace.restore()).showSample, true);
  workspace.markSample(sample.id);
  workspace.recordOpened(sample.id);
  workspace.setSession([sample.id], sample.id);
  workspace.flush();
  const restarted = new Workspace(state);
  const intro = await restarted.restore();
  assert.equal(intro.showSample, true);
  assert.deepEqual(intro.tabs, []);
  assert.deepEqual(intro.recent, []);

  const [document] = await restarted.open([file('document')]);
  restarted.setSession([document.id], document.id);
  restarted.setSession([], null);
  restarted.flush();
  assert.equal((await new Workspace(state).restore()).showSample, false);
});

test('keeps encrypted provider settings and revokes approval when switching service addresses', t => {
  const { state } = fixture(t);
  const workspace = new Workspace(state);
  workspace.approve('deepLX');
  assert.equal(workspace.saveProviderConfiguration('deepLX', 'ciphertext', true), true);
  const restarted = new Workspace(state);
  assert.equal(restarted.providerConfiguration('deepLX'), 'ciphertext');
  assert.deepEqual(restarted.state.approved, []);
  assert.equal(restarted.providerConfiguration('toString'), undefined);
});

test('restricts local access to authorized documents and skips missing tabs on restore', async t => {
  const { file, state } = fixture(t);
  const first = file('first');
  const second = file('second');
  const workspace = new Workspace(state);
  const [a, b] = await workspace.open([first, second, state]);
  assert.ok(workspace.pathFor(a.id));
  assert.equal(workspace.pathFor(first), undefined);
  workspace.setSession([a.id, b.id], a.id);
  workspace.flush();
  rmSync(first);
  const restored = await new Workspace(state).restore();
  assert.equal(restored.active, b.id);
  assert.equal(restored.tabs.length, 1);
  assert.equal(restored.missing, 1);
});

test('refreshes replaced file metadata and forgets closed document access independently of recent history', async t => {
  const { file, state } = fixture(t);
  const filename = file('replaced');
  const workspace = new Workspace(state);
  const [document] = await workspace.open([filename]);
  workspace.recordOpened(document.id);
  writeFileSync(filename, '%PDF-replacement-with-a-different-size');
  assert.ok((await workspace.refresh(document.id)).size > document.size);
  workspace.forget(document.id);
  assert.equal(workspace.pathFor(document.id), undefined);
  assert.equal(await workspace.refresh(document.id), null);
  workspace.flush();
  const restarted = new Workspace(state);
  assert.equal((await restarted.restore()).recent.length, 1);
  assert.equal(restarted.pathFor(document.id), undefined);
  assert.equal((await restarted.reopen(document.id)).id, document.id);
});

test('restores hand-edited chapters only for the same PDF contents', async t => {
  const { file, state } = fixture(t);
  const filename = file('chapters');
  const prefix = '%PDF-' + 'a'.repeat(1024);
  writeFileSync(filename, prefix + 'X');
  const workspace = new Workspace(state);
  const [document] = await workspace.open([filename]);
  const chapters = [{ title: 'Introduction', page: 2 }];
  assert.equal(await workspace.saveOutline(document.id, chapters), true);
  assert.deepEqual(await workspace.outline(document.id), chapters);
  writeFileSync(filename, prefix + 'Y');
  await workspace.refresh(document.id);
  assert.deepEqual(await workspace.outline(document.id), []);
  writeFileSync(filename, prefix + 'X');
  await workspace.refresh(document.id);
  assert.deepEqual(await workspace.outline(document.id), chapters);
});
