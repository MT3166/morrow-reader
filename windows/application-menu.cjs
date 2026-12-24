'use strict';

function buildApplicationMenu({ command, recent = [], canUseDocument = false, tabCount = 0, dialogOpen = false, updateReady = false }) {
  const available = !dialogOpen;
  const documentAvailable = available && canUseDocument;
  const action = (label, name, enabled, accelerator, value) => ({
    label, enabled, ...(accelerator ? { accelerator, registerAccelerator: false } : {}),
    click: () => value === undefined ? command(name) : command(name, value),
  });
  const names = recent.map(file => file.name.toLowerCase());
  const recentItems = recent.map(file => action(
    names.indexOf(file.name.toLowerCase()) === names.lastIndexOf(file.name.toLowerCase())
      ? file.name : `${file.name} — ${file.directory}`,
    'recent', available, null, file.id,
  ));
  return [
    { label: '文件', submenu: [
      action('打开 PDF…', 'open', available, 'CommandOrControl+O'),
      { label: '最近打开', submenu: recentItems.length ? [...recentItems, { type: 'separator' }, action('清除记录', 'clearRecent', available)] : [{ label: '没有最近打开的 PDF', enabled: false }] },
      action('打开阅读示例', 'sample', available),
      action('添加到 PDF 打开方式', 'registerPDF', available),
      { type: 'separator' },
      action('关闭标签', 'closeTab', available && tabCount > 0, 'CommandOrControl+W'),
      { label: '关闭窗口', role: 'close', accelerator: 'CommandOrControl+Shift+W', enabled: available },
    ] },
    { label: '编辑', submenu: [
      { role: 'undo' }, { role: 'redo' }, { type: 'separator' },
      { role: 'cut' }, { role: 'copy' }, { role: 'paste' }, { role: 'selectAll' },
      { type: 'separator' }, action('在 PDF 中查找…', 'find', documentAvailable, 'CommandOrControl+F'),
    ] },
    { label: '显示', submenu: [
      action('放大 PDF', 'zoomIn', documentAvailable, 'CommandOrControl+='),
      action('缩小 PDF', 'zoomOut', documentAvailable, 'CommandOrControl+-'),
      { label: '缩放比例', enabled: documentAvailable, submenu: [50, 75, 100, 125, 150, 200, 300, 400].map(level => action(`${level}%`, 'zoom', documentAvailable, null, String(level / 100))) },
      action('实际大小', 'zoom', documentAvailable, 'CommandOrControl+0', '1'),
      action('适合宽度', 'zoom', documentAvailable, null, 'page-width'),
    ] },
    { label: '窗口', submenu: [
      action('上一个 PDF 标签', 'switchTab', available && tabCount > 1, 'Control+Shift+Tab', -1),
      action('下一个 PDF 标签', 'switchTab', available && tabCount > 1, 'Control+Tab', 1),
      { type: 'separator' }, { label: '最小化', role: 'minimize' }, action('最大化或还原', 'toggleMaximize', available),
    ] },
    { label: '帮助', submenu: [
      action('检查更新…', 'checkUpdate', available),
      { ...action('立即重启并更新', 'installUpdate', available), visible: updateReady },
      action('发布页面（AtomGit）', 'updateReleases', available),
      action('GitHub 备用下载', 'githubReleases', available),
    ] },
  ];
}

function buildTabContextMenu({ filePath, copy, reveal, close }) {
  const items = [];
  if (filePath) items.push(
    { label: '复制文件路径', click: () => copy(filePath) },
    { label: '在文件夹中显示', click: () => reveal(filePath) },
    { type: 'separator' },
  );
  items.push({ label: '关闭标签', click: close });
  return items;
}

module.exports = { buildApplicationMenu, buildTabContextMenu };
