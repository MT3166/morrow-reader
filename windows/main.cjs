'use strict';

const { app, BrowserWindow, clipboard, dialog, ipcMain, Menu, net, protocol, safeStorage, session, shell } = require('electron');
const { existsSync, mkdirSync } = require('node:fs');
const { open } = require('node:fs/promises');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { Workspace, fileRevision, readFlags } = require('./workspace.cjs');
const { buildApplicationMenu, buildTabContextMenu } = require('./application-menu.cjs');
const { registerPDF, defaultAppsURL } = require('./file-association.cjs');
const { providers, directions } = require('./providers.cjs');
const { providerEndpoint, validateSettings } = require('./translation-requests.cjs');
const { translateSelection } = require('./translation-service.cjs');
const { createUpdates, releasesURL, githubURL } = require('./updates.cjs');
const { signInURL, canNavigate, isSessionCookie, createDoubaoSession } = require('./doubao-session.cjs');

const entry = 'morrow://reader/index.html';
const resourceDirectory = app.isPackaged ? process.resourcesPath : path.join(__dirname, '../Sources/MorrowReader/Resources');
const pdfAssets = /^\/node_modules\/pdfjs-dist\/(?:build\/pdf(?:\.worker)?\.mjs|web\/(?:pdf_viewer\.(?:mjs|css)|images\/[\w-][\w.-]*)|(?:cmaps|standard_fonts|wasm|iccs)\/[\w-][\w.-]*)$/;
const appAssets = new Set(['/index.html', '/reader.css', '/reader.mjs', '/pdf.mjs', '/navigation.mjs', '/selection.mjs',
  '/page-text.mjs', '/page-translation.mjs', '/page-layout.mjs']);
const maxResponseSize = 2 * 1024 * 1024;
let window;
let workspace;
let windowLoaded = false;
let pendingFiles = process.argv.slice(1);
let menuState = { canUseDocument: false, tabCount: 0, dialogOpen: false };
let updates;
let updateReady = false;
let pageMode = false;
const pageApprovals = new Map();
const pageRequests = new Map();
const selectionRequests = new Map();
let doubaoPartition;
let doubaoSession;
let doubaoLogin;
let doubaoAuthenticationRejected = false;

protocol.registerSchemesAsPrivileged([{ scheme: 'morrow', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true } }]);

function fromReader(handler) {
  return (event, ...args) => {
    if (event.sender !== window?.webContents || event.senderFrame?.url !== entry || event.senderFrame?.parent) return;
    return handler(...args);
  };
}

async function openPaths(paths) {
  const files = await workspace.open(paths);
  return { files, failed: paths.length - files.length };
}

async function openSample() {
  const result = await openPaths([path.join(resourceDirectory, 'Reading Sample.pdf')]);
  for (const file of result.files) {
    workspace.markSample(file.id);
    file.sample = true;
  }
  return result;
}

async function readRange(id, begin, end) {
  const document = workspace.documents.get(id);
  if (!document || !Number.isSafeInteger(begin) || !Number.isSafeInteger(end) ||
      begin < 0 || end <= begin || end > document.size || end - begin > 4 * 1024 * 1024) return null;
  let file;
  try {
    file = await open(document.filename, readFlags);
    const info = await file.stat({ bigint: true });
    if (!info.isFile() || fileRevision(info) !== document.revision) return null;
    const buffer = new Uint8Array(end - begin);
    let offset = 0;
    while (offset < buffer.length) {
      const { bytesRead } = await file.read(buffer, offset, buffer.length - offset, begin + offset);
      if (!bytesRead) return null;
      offset += bytesRead;
    }
    return fileRevision(await file.stat({ bigint: true })) === document.revision ? buffer : null;
  } catch { return null; }
  finally { await file?.close().catch(() => {}); }
}

function loadConfiguration(provider) {
  if (!Object.hasOwn(providers, provider)) return { error: 'unavailable' };
  const ciphertext = workspace.providerConfiguration(provider);
  if (!ciphertext) return { value: {} };
  try {
    if (!safeStorage.isEncryptionAvailable()) return { error: 'secureStorage' };
    return { value: JSON.parse(safeStorage.decryptString(Buffer.from(ciphertext, 'base64'))) };
  } catch { return { error: 'secureStorage' }; }
}

function getDoubaoSession() {
  if (!doubaoSession) {
    doubaoPartition = session.fromPartition('persist:morrow-doubao');
    doubaoPartition.setPermissionRequestHandler((_contents, _permission, callback) => callback(false));
    doubaoPartition.setPermissionCheckHandler(() => false);
    doubaoSession = createDoubaoSession(doubaoPartition);
  }
  return doubaoSession;
}

async function openDoubaoLogin() {
  if (doubaoLogin) {
    doubaoLogin.focus();
    return { opened: true };
  }
  const account = getDoubaoSession();
  const initial = await account.isSignedIn().catch(() => false);
  if (doubaoLogin) {
    doubaoLogin.focus();
    return { opened: true };
  }
  if (!window || window.isDestroyed()) return { error: 'unavailable' };
  const login = new BrowserWindow({ parent: window, modal: true, width: 960, height: 740, title: '登录豆包',
    webPreferences: { session: doubaoPartition, sandbox: true, contextIsolation: true, nodeIntegration: false } });
  doubaoLogin = login;
  login.removeMenu();
  login.webContents.on('will-navigate', (event, url) => { if (!canNavigate(url)) event.preventDefault(); });
  login.webContents.on('will-redirect', (event, url) => { if (!canNavigate(url)) event.preventDefault(); });
  login.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  let changed = false;
  let closeTimer;
  const onCookie = async (_event, cookie, _cause, removed) => {
    if (!isSessionCookie(cookie)) return;
    changed = true;
    if (removed) return;
    if (!await account.isSignedIn().catch(() => false) || login.isDestroyed()) return;
    doubaoAuthenticationRejected = false;
    if (!initial || hadRejectedSession) {
      clearTimeout(closeTimer);
      closeTimer = setTimeout(() => { if (!login.isDestroyed()) login.close(); }, 500);
    }
  };
  const hadRejectedSession = doubaoAuthenticationRejected;
  doubaoPartition.cookies.on('changed', onCookie);
  login.on('closed', async () => {
    clearTimeout(closeTimer);
    doubaoPartition.cookies.removeListener('changed', onCookie);
    doubaoLogin = null;
    if (!window || window.isDestroyed()) return;
    const signedIn = !doubaoAuthenticationRejected && await account.isSignedIn().catch(() => false);
    if (window && !window.isDestroyed() && (changed || signedIn !== initial)) window.webContents.send('reader:doubaoSessionChanged');
  });
  try { await login.loadURL(signInURL); }
  catch {
    if (!login.isDestroyed()) { login.close(); return { error: 'unavailable' }; }
  }
  return { opened: true };
}

async function providerStatus(provider) {
  if (Object.hasOwn(providers, provider) && providers[provider].signIn) {
    const endpoint = providerEndpoint(provider, {});
    if (doubaoAuthenticationRejected || !await getDoubaoSession().isSignedIn().catch(() => false)) {
      return { error: 'signInRequired' };
    }
    return { host: endpoint.host, endpoint: endpoint.href, approved: workspace.state.approved.includes(provider) };
  }
  const saved = loadConfiguration(provider);
  if (saved.error) return saved;
  const settings = validateSettings(provider, saved.value);
  if (settings.error) return settings;
  const endpoint = providerEndpoint(provider, settings.value);
  return { host: endpoint.host, endpoint: endpoint.href, approved: workspace.state.approved.includes(provider) };
}

async function saveConfiguration(provider, rawSettings) {
  if (!Object.hasOwn(providers, provider) || !providers[provider].isConfigurable) return { error: 'unavailable' };
  const settings = validateSettings(provider, rawSettings);
  if (settings.error) return settings;
  const previous = loadConfiguration(provider);
  if (previous.error) return previous;
  const address = providerEndpoint(provider, settings.value).href;
  let previousAddress;
  try { previousAddress = providerEndpoint(provider, previous.value).href; } catch { /* absent optional endpoint */ }
  try {
    if (!safeStorage.isEncryptionAvailable()) return { error: 'secureStorage' };
    const ciphertext = safeStorage.encryptString(JSON.stringify(settings.value)).toString('base64');
    if (!workspace.saveProviderConfiguration(provider, ciphertext, previousAddress !== address)) return { error: 'secureStorage' };
    return providerStatus(provider);
  } catch { return { error: 'secureStorage' }; }
}

async function translateWithProvider(provider, direction, text, options) {
  if (!providers[provider]?.signIn) {
    const saved = loadConfiguration(provider);
    return saved.error ? saved : translateSelection(provider, direction, text, saved.value, options);
  }
  const status = await providerStatus(provider);
  if (status.error) return status;
  const result = await translateSelection(provider, direction, text, {}, { ...options, fetcher: getDoubaoSession().fetch });
  if (result.error === 'authentication') {
    doubaoAuthenticationRejected = true;
    return { error: 'signInRequired' };
  }
  return result;
}

function progressFor(id, signal) {
  let last = 0;
  return partial => {
    if (signal.aborted || !window || window.isDestroyed() || Date.now() - last < 80) return;
    last = Date.now();
    window.webContents.send('reader:translationProgress', id, partial);
  };
}

async function translate(provider, direction, text, context, id) {
  if (!Number.isSafeInteger(id) || id < 1 || selectionRequests.has(id)) return { error: 'unavailable' };
  if (!Object.hasOwn(providers, provider) || !Object.hasOwn(directions, direction)) return { error: 'unavailable' };
  if (pageMode) return { error: 'canceled' };
  if (!workspace.state.approved.includes(provider)) return { error: 'notApproved' };
  const localContext = provider === 'caiyun' && typeof context === 'string' ? context.slice(0, 1000) : undefined;
  const controller = new AbortController();
  selectionRequests.set(id, controller);
  try {
    return await translateWithProvider(provider, direction, text, {
      context: localContext, signal: controller.signal, onProgress: progressFor(id, controller.signal),
    });
  } finally { selectionRequests.delete(id); }
}

async function pageProviderStatus(provider) {
  const status = await providerStatus(provider);
  if (status.error) return status;
  return { ...status, approved: pageApprovals.get(provider) === status.endpoint };
}

async function translatePageBlock(id, provider, direction, text) {
  if (!pageMode) return { error: 'canceled' };
  if (!Number.isSafeInteger(id) || id < 1 || pageRequests.has(id)) return { error: 'unavailable' };
  const controller = new AbortController();
  pageRequests.set(id, { controller, provider });
  try {
    const status = await pageProviderStatus(provider);
    if (controller.signal.aborted) return { error: 'canceled' };
    if (status.error) return status;
    if (!status.approved) return { error: 'notApproved' };
    return await translateWithProvider(provider, direction, text, {
      signal: controller.signal, onProgress: progressFor(id, controller.signal),
    });
  }
  finally { pageRequests.delete(id); }
}

function setPageMode(enabled) {
  if (enabled === pageMode) return;
  pageMode = enabled;
  if (pageMode) for (const controller of selectionRequests.values()) controller.abort();
  else for (const { controller } of pageRequests.values()) controller.abort();
}

async function chooseFiles() {
  const { canceled, filePaths } = await dialog.showOpenDialog(window, {
    properties: ['openFile', 'multiSelections'], filters: [{ name: 'PDF', extensions: ['pdf'] }],
  });
  return canceled ? { files: [], failed: 0 } : openPaths(filePaths);
}

function receiveFiles(paths) {
  const candidates = paths.filter(file => path.extname(file).toLowerCase() === '.pdf');
  if (candidates.length === 0) return;
  if (!windowLoaded) pendingFiles.push(...candidates);
  else void openPaths(candidates.map(file => path.resolve(file))).then(result => window?.webContents.send('reader:files', result));
}

function rebuildMenu() {
  if (!window || !workspace) return;
  const command = (name, value) => {
    if (name === 'checkUpdate') { void updates.check({ manual: true }); return; }
    if (name === 'installUpdate') { updates.install(); return; }
    if (name === 'updateReleases') { void shell.openExternal(releasesURL).catch(() => {}); return; }
    if (name === 'githubReleases') { void shell.openExternal(githubURL).catch(() => {}); return; }
    if (name === 'toggleMaximize') {
      if (window.isMaximized()) window.unmaximize();
      else window.maximize();
      return;
    }
    if (name === 'registerPDF') {
      if (process.platform !== 'win32' || !app.isPackaged) {
        void dialog.showMessageBox(window, { message: '请从打包后的 Windows 版添加 PDF 打开方式。' });
        return;
      }
      try {
        registerPDF(process.execPath);
        void dialog.showMessageBox(window, {
          message: 'Morrow Reader 已添加到 PDF 打开方式。',
          detail: '如需设为默认应用，请在 Windows 设置中选择 .pdf，再选择 Morrow Reader。',
          buttons: ['打开默认应用设置', '完成'], cancelId: 1,
        }).then(({ response }) => {
          if (response === 0) return shell.openExternal(defaultAppsURL);
        }).catch(() => {});
      } catch {
        void dialog.showMessageBox(window, { type: 'error', message: '无法添加到 PDF 打开方式。' });
      }
      return;
    }
    if (windowLoaded) window.webContents.send('reader:command', name, value);
  };
  window.setMenu(Menu.buildFromTemplate(buildApplicationMenu({ command, recent: workspace.recent(), updateReady, ...menuState })));
}

function startUpdates() {
  const installed = process.platform === 'win32' && app.isPackaged && existsSync(path.join(process.resourcesPath, 'app-update.yml'));
  const signedUpdates = installed && require('./package.json').signedUpdates === true;
  const engine = signedUpdates ? require('electron-updater').autoUpdater : null;
  updates = createUpdates(engine, {
    current: app.getVersion(), installed,
    async offer({ version, url }) {
      if (!window || window.isDestroyed()) return;
      const source = url.startsWith(releasesURL) ? 'AtomGit' : 'GitHub';
      const { response } = await dialog.showMessageBox(window, {
        message: `发现新版本 ${version}`, detail: `当前版本 ${app.getVersion()}，将通过浏览器下载${installed ? '安装包' : '便携版'}。`,
        buttons: [`从 ${source} 下载`, '暂不更新', 'GitHub 发布页'], cancelId: 1,
      });
      if (response === 0 || response === 2) await shell.openExternal(response === 0 ? url : githubURL);
    },
    notify: message => { if (window && !window.isDestroyed()) void dialog.showMessageBox(window, { message }); },
    changed: state => { updateReady = state.ready; rebuildMenu(); },
  });
  if (process.platform !== 'win32' || !app.isPackaged) return;
  setTimeout(() => void updates.check(), 15_000).unref();
  setInterval(() => void updates.check(), 6 * 60 * 60 * 1000).unref();
}

function bindIPC() {
  const handlers = {
    async restore() { return { ...await workspace.restore(), providers }; },
    async startupFiles() {
      const files = pendingFiles.filter(file => path.extname(file).toLowerCase() === '.pdf');
      pendingFiles = [];
      return openPaths(files.map(file => path.resolve(file)));
    },
    open: chooseFiles,
    drop: paths => openPaths(Array.isArray(paths) ? paths.slice(0, 30) : []),
    sample: openSample,
    recent: id => workspace.reopen(id),
    refresh: id => workspace.refresh(id),
    recordOpened(id) { const recent = workspace.recordOpened(id); rebuildMenu(); return recent; },
    clearRecent() { workspace.clearRecent(); rebuildMenu(); },
    readRange,
    outline: id => workspace.outline(id),
    saveOutline: (id, items) => workspace.saveOutline(id, items),
    openDoubaoLogin,
    providerStatus,
    providerConfiguration(provider) { return Object.hasOwn(providers, provider) && providers[provider].isConfigurable
      ? loadConfiguration(provider) : { error: 'unavailable' }; },
    async saveConfiguration(provider, settings) {
      const result = await saveConfiguration(provider, settings);
      if (!result.error) {
        if (pageApprovals.get(provider) !== result.endpoint) pageApprovals.delete(provider);
        for (const request of pageRequests.values()) if (request.provider === provider) request.controller.abort();
      }
      return result;
    },
    async approve(provider, endpoint) {
      const status = await providerStatus(provider);
      if (status.error) return status;
      if (status.endpoint !== endpoint) return status;
      workspace.approve(provider);
      return { ...status, approved: true };
    },
    translate,
    pageProviderStatus,
    async approvePage(provider, endpoint) {
      if (!pageMode) return { error: 'canceled' };
      const status = await pageProviderStatus(provider);
      if (!pageMode) return { error: 'canceled' };
      if (!status.error && status.endpoint === endpoint) {
        pageApprovals.set(provider, endpoint);
        return { ...status, approved: true };
      }
      return status;
    },
    translatePageBlock,
    copy: text => { if (typeof text === 'string' && text.length <= maxResponseSize) clipboard.writeText(text); },
  };
  for (const [name, handler] of Object.entries(handlers)) ipcMain.handle(`reader:${name}`, fromReader(handler));
  ipcMain.on('reader:tabContextMenu', fromReader((id, x, y) => {
    const document = workspace.documents.get(id);
    if (!document || !Number.isInteger(x) || !Number.isInteger(y)) return;
    const menu = Menu.buildFromTemplate(buildTabContextMenu({
      filePath: document.sample ? undefined : document.filename,
      copy: filename => clipboard.writeText(filename),
      reveal: filename => shell.showItemInFolder(filename),
      close: () => window?.webContents.send('reader:command', 'closeTab', id),
    }));
    menu.popup({ window, x, y });
  }));
  ipcMain.on('reader:session', fromReader((ids, active) => { if (Array.isArray(ids)) workspace.setSession(ids, active); }));
  ipcMain.on('reader:forget', fromReader(id => workspace.forget(id)));
  ipcMain.on('reader:pageMode', fromReader(enabled => setPageMode(enabled === true)));
  ipcMain.on('reader:cancelPageBlock', fromReader(id => pageRequests.get(id)?.controller.abort()));
  ipcMain.on('reader:cancelSelection', fromReader(id => selectionRequests.get(id)?.abort()));
  ipcMain.on('reader:view', fromReader((id, view) => workspace.setView(id, view)));
  ipcMain.on('reader:preferences', fromReader(value => {
    if (!value || typeof value !== 'object') return;
    const { provider, direction, sidebar, navigation, leftWidth, rightWidth } = value;
    workspace.setPreferences({
      provider: Object.hasOwn(providers, provider) ? provider : 'bilibili',
      direction: Object.hasOwn(directions, direction) ? direction : 'automaticToChinese',
      sidebar: sidebar !== false, navigation: navigation === 'pages' ? 'pages' : 'outline',
      leftWidth: Number.isFinite(leftWidth) ? Math.min(380, Math.max(155, leftWidth)) : 214,
      rightWidth: Number.isFinite(rightWidth) ? Math.max(240, rightWidth) : 310,
    });
  }));
  ipcMain.on('reader:menuState', fromReader(value => {
    if (!value || !Number.isSafeInteger(value.tabCount) || value.tabCount < 0) return;
    const { canUseDocument, tabCount, dialogOpen } = value;
    if (menuState.canUseDocument === canUseDocument && menuState.tabCount === tabCount && menuState.dialogOpen === dialogOpen) return;
    menuState = { canUseDocument: canUseDocument === true, tabCount, dialogOpen: dialogOpen === true };
    rebuildMenu();
  }));
  ipcMain.on('reader:ready', fromReader(() => {
    if (windowLoaded) return;
    windowLoaded = true;
    const files = pendingFiles;
    pendingFiles = [];
    receiveFiles(files);
  }));
  ipcMain.on('reader:flush', fromReader(() => workspace.flush()));
}

function createWindow() {
  window = new BrowserWindow({ width: 1280, height: 820, minWidth: 860, minHeight: 520, title: 'Morrow Reader',
    show: false, backgroundColor: '#e8ebef',
    icon: path.join(resourceDirectory, 'MorrowReaderIcon.png'),
    webPreferences: { preload: path.join(__dirname, 'preload.cjs'), sandbox: true, contextIsolation: true, nodeIntegration: false } });
  window.webContents.on('will-navigate', event => event.preventDefault());
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.session.setPermissionRequestHandler((_contents, _permission, callback) => callback(false));
  window.webContents.session.setPermissionCheckHandler(() => false);
  window.once('ready-to-show', () => window?.show());
  window.on('closed', () => {
    for (const controller of selectionRequests.values()) controller.abort();
    setPageMode(false);
    pageApprovals.clear();
    window = null;
    windowLoaded = false;
  });
  rebuildMenu();
  window.loadURL(entry);
}

if (!app.requestSingleInstanceLock()) app.quit();
else {
  if (process.platform === 'win32') app.setAppUserModelId('com.morrowreader.windows');
  app.on('second-instance', (_event, args, cwd) => {
    receiveFiles(args.slice(1).map(file => path.resolve(cwd, file)));
    if (window?.isMinimized()) window.restore();
    window?.focus();
  });
  app.on('open-file', (event, file) => { event.preventDefault(); receiveFiles([file]); });
  app.on('window-all-closed', () => app.quit());
  app.on('before-quit', () => workspace?.flush());
  app.whenReady().then(() => {
    protocol.handle('morrow', request => {
      const url = new URL(request.url);
      if (url.host !== 'reader' || (!appAssets.has(url.pathname) && !pdfAssets.test(url.pathname))) return new Response(null, { status: 404 });
      return net.fetch(pathToFileURL(path.join(__dirname, url.pathname)).href);
    });
    const stateDirectory = app.getPath('userData');
    mkdirSync(stateDirectory, { recursive: true });
    workspace = new Workspace(path.join(stateDirectory, 'workspace.json'));
    Menu.setApplicationMenu(null);
    bindIPC();
    startUpdates();
    createWindow();
  });
}
