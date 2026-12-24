'use strict';

const repository = 'MT3166/morrow-reader';
const releasesURL = `https://atomgit.com/${repository}/releases`;
const githubURL = `https://github.com/${repository}/releases`;

async function latestRelease(current, suffix, fetcher = fetch) {
  const sources = [
    [`https://api.atomgit.com/api/v5/repos/${repository}/releases/latest?type=latest`, releasesURL],
    [`https://api.github.com/repos/${repository}/releases/latest`, githubURL],
  ];
  for (const [api, base] of sources) {
    try {
      const response = await fetcher(api, { signal: AbortSignal.timeout(8000), redirect: 'error' });
      if (!response.ok) continue;
      const data = await response.json();
      const tag = data.tag_name;
      if (data.draft || data.prerelease !== false || data.release_status === 'pre' || !/^v\d{1,9}\.\d{1,9}\.\d{1,9}$/.test(tag)) continue;
      const version = tag.slice(1);
      const name = `MorrowReader-${version}-windows-x64-${suffix}`;
      if (!data.assets?.some(asset => asset.name === name)) continue;
      const installed = current.split('.').map(Number);
      const difference = version.split('.').map((part, i) => Number(part) - installed[i]).find(delta => delta !== 0);
      const directory = `${base}/download/${tag}/`;
      return { version, newer: difference > 0, url: directory + name, directory,
        signedFeed: data.assets.some(asset => asset.name === 'latest.yml') };
    } catch { continue; }
  }
  throw new Error('No release source available');
}

function createUpdates(engine, { notify, changed = () => {}, current, offer, installed = true, fetcher }) {
  let phase = 'idle';
  let version;
  let manual = false;
  let prompted;

  function setPhase(next) {
    phase = next;
    changed({ ready: phase === 'ready' });
  }

  function failed() {
    if (phase === 'installing') {
      setPhase('ready');
      notify('无法启动更新安装。请退出应用后重试。');
      return;
    }
    const report = manual;
    manual = false;
    setPhase('idle');
    if (report) notify('无法检查或下载更新。请稍后重试。');
  }

  engine?.on('update-not-available', () => {
    const report = manual;
    manual = false;
    setPhase('idle');
    if (report) notify('当前已是最新版。');
  });
  engine?.on('update-available', () => {
    setPhase('downloading');
    if (manual) notify('发现新版本，正在后台下载。');
  });
  engine?.on('update-downloaded', update => {
    const report = manual;
    manual = false;
    version = update.version;
    setPhase('ready');
    if (report) notify(`版本 ${version} 已下载，将在退出时安装。可从「帮助」菜单立即重启更新。`);
  });
  engine?.on('error', failed);
  if (engine) {
    engine.autoDownload = true;
    engine.autoInstallOnAppQuit = true;
    engine.disableWebInstaller = true;
    engine.allowPrerelease = false;
    engine.allowDowngrade = false;
  }

  return {
    async check({ manual: requested = false } = {}) {
      if (!engine && !current) {
        if (requested) notify('自动安装适用于已签名的 Windows 安装版。请从发布页面下载新版。');
        return;
      }
      if (phase === 'ready') {
        if (requested) notify(`版本 ${version} 已下载，将在退出时安装。可从「帮助」菜单立即重启更新。`);
        return;
      }
      if (phase === 'downloading') {
        if (requested) { manual = true; notify('正在后台下载更新。'); }
        return;
      }
      if (phase === 'installing') return;
      manual ||= requested;
      if (phase === 'checking') return;
      setPhase('checking');
      try {
        if (current) {
          const release = await latestRelease(current, installed ? 'setup.exe' : 'portable.zip', fetcher);
          if (!release.newer || !engine || !release.signedFeed) {
            if (!release.newer) {
              if (manual) notify('当前已是最新版。');
            } else if (manual || prompted !== release.version) {
              await offer(release);
              prompted = release.version;
            }
            return;
          }
          engine.setFeedURL({ provider: 'generic', url: release.directory, useMultipleRangeRequest: false });
        }
        const result = await engine.checkForUpdates();
        if (result?.downloadPromise) await result.downloadPromise;
      }
      catch { if (phase !== 'idle') failed(); }
      finally { if (phase === 'checking') { manual = false; setPhase('idle'); } }
    },
    install() {
      if (phase !== 'ready') return false;
      setPhase('installing');
      try { engine.quitAndInstall(true, true); }
      catch { failed(); }
      return phase === 'installing';
    },
  };
}

module.exports = { createUpdates, latestRelease, releasesURL, githubURL };
