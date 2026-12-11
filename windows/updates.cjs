'use strict';

function createUpdates(engine, { notify, changed = () => {} }) {
  let phase = 'idle';
  let version;
  let manual = false;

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
      if (!engine) {
        if (requested) notify('自动更新适用于已签名的 Windows 安装版。可在 GitHub Releases 获取新版。');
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
        const result = await engine.checkForUpdates();
        if (result?.downloadPromise) await result.downloadPromise;
        if (phase === 'checking') setPhase('idle');
      }
      catch { if (phase !== 'idle') failed(); }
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

module.exports = { createUpdates };
