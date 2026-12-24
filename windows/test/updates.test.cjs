'use strict';

const { EventEmitter } = require('node:events');
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { createUpdates, latestRelease } = require('../updates.cjs');

function release(version, suffix = 'setup.exe') {
  return { tag_name: 'v' + version, prerelease: false,
    assets: [{ name: `MorrowReader-${version}-windows-x64-${suffix}`, browser_download_url: 'https://invalid.example/' }] };
}

test('checks AtomGit first and builds a trusted installer URL from a stable version', async () => {
  const calls = [];
  const result = await latestRelease('0.7.9', 'setup.exe', async url => {
    calls.push(url);
    return Response.json(release('0.7.10'));
  });
  assert.equal(calls.length, 1);
  assert.equal(new URL(calls[0]).hostname, 'api.atomgit.com');
  assert.equal(result.url, 'https://atomgit.com/MT3166/morrow-reader/releases/download/v0.7.10/MorrowReader-0.7.10-windows-x64-setup.exe');
  assert.equal(result.newer, true);
});

test('unreachable, incomplete or preview releases fall back to GitHub and never downgrade', async () => {
  for (const data of [null, { ...release('0.9.0'), prerelease: true }, release('0.9.0-beta'), release('0.9.0')]) {
    const result = await latestRelease('0.8.0', 'portable.zip', async url => {
      if (new URL(url).hostname === 'api.github.com') return Response.json(release('0.7.1', 'portable.zip'));
      if (!data) throw Error('offline');
      return Response.json(data);
    });
    assert.equal(result.newer, false);
    assert.equal(new URL(result.url).hostname, 'github.com');
  }
});

test('unsigned builds offer a newer download once per session and allow another manual check', async () => {
  const offered = [];
  const updates = createUpdates(null, {
    current: '0.7.0', installed: false, fetcher: async () => Response.json(release('0.7.1', 'portable.zip')),
    offer: item => offered.push(item.url), notify: assert.fail,
  });
  await updates.check();
  await updates.check();
  assert.equal(offered.length, 1);
  await updates.check({ manual: true });
  assert.equal(offered.length, 2);
  assert.match(offered[0], /windows-x64-portable.zip$/);
  assert.equal(updates.install(), false);
});

test('an unsigned release cannot enter the signed auto-install path', async () => {
  const { engine, checks } = fixture();
  const offered = [];
  let signed = false;
  let feed;
  engine.setFeedURL = config => { feed = config.url; };
  const updates = createUpdates(engine, { current: '0.7.0', notify: assert.fail, offer: item => offered.push(item),
    fetcher: async () => {
      const data = release('0.7.1');
      if (signed) data.assets.push({ name: 'latest.yml' });
      return Response.json(data);
    },
  });
  await updates.check();
  assert.equal(checks(), 0);
  assert.equal(offered.length, 1);
  signed = true;
  await updates.check();
  assert.equal(checks(), 1);
  assert.equal(feed, 'https://atomgit.com/MT3166/morrow-reader/releases/download/v0.7.1/');
});

function fixture(outcome = 'none') {
  const engine = new EventEmitter();
  const dialogs = [];
  let checks = 0;
  let installs = 0;
  engine.checkForUpdates = async () => {
    checks++;
    if (outcome === 'failed') throw new Error('offline');
    if (outcome === 'none') engine.emit('update-not-available');
    else {
      engine.emit('update-available', { version: '0.6.0' });
      if (outcome === 'download-failed') return { downloadPromise: Promise.reject(new Error('download failed')) };
    }
  };
  engine.quitAndInstall = () => { installs++; };
  const status = [];
  const updates = createUpdates(engine, { notify: message => dialogs.push(message), changed: value => status.push(value) });
  return { engine, dialogs, status, updates, checks: () => checks, installs: () => installs };
}

test('scheduled checks stay quiet and manual checks report that the version is current', async () => {
  const { engine, updates, dialogs, checks } = fixture();
  assert.equal(engine.autoDownload, true);
  assert.equal(engine.autoInstallOnAppQuit, true);
  await updates.check();
  assert.deepEqual(dialogs, []);
  await updates.check({ manual: true });
  assert.equal(checks(), 2);
  assert.equal(dialogs.length, 1);
  assert.match(dialogs[0], /最新版/);
});

test('a downloaded update can install now and periodic checks do not prompt or repeat it', async () => {
  const { engine, updates, dialogs, status, checks, installs } = fixture('new');
  await updates.check();
  await updates.check();
  assert.equal(checks(), 1);
  assert.equal(updates.install(), false);
  engine.emit('update-downloaded', { version: '0.6.0' });
  assert.equal(status.at(-1).ready, true);
  assert.deepEqual(dialogs, []);
  assert.equal(updates.install(), true);
  assert.equal(updates.install(), false);
  assert.equal(installs(), 1);
});

test('a failed manual check can be retried and an unavailable updater leaves portable builds usable', async () => {
  const { updates, checks, dialogs } = fixture('failed');
  await updates.check({ manual: true });
  await updates.check();
  assert.equal(checks(), 2);
  assert.equal(dialogs.length, 1);
  assert.match(dialogs[0], /无法检查/);
  const notices = [];
  const portable = createUpdates(null, { notify: message => notices.push(message) });
  await portable.check();
  await portable.check({ manual: true });
  assert.equal(portable.install(), false);
  assert.equal(notices.length, 1);
  assert.match(notices[0], /安装版/);
});

test('a rejected background download leaves the next manual check available', async () => {
  const { updates, checks, dialogs } = fixture('download-failed');
  await updates.check();
  assert.deepEqual(dialogs, []);
  await updates.check({ manual: true });
  assert.equal(checks(), 2);
  assert.match(dialogs.at(-1), /无法检查或下载/);
});

test('an installer startup error keeps the downloaded version available for retry', async () => {
  const { engine, updates, status, dialogs } = fixture('new');
  await updates.check();
  engine.emit('update-downloaded', { version: '0.6.0' });
  engine.quitAndInstall = () => engine.emit('error', new Error('could not start'));
  assert.equal(updates.install(), false);
  assert.equal(status.at(-1).ready, true);
  assert.match(dialogs.at(-1), /无法启动更新安装/);
});
