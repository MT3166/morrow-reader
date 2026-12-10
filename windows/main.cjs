'use strict';

const { app, BrowserWindow, clipboard, dialog, ipcMain, Menu, net, protocol } = require('electron');
const { mkdirSync } = require('node:fs');
const { open } = require('node:fs/promises');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { Workspace, fileRevision, readFlags } = require('./workspace.cjs');
const core = require(app.isPackaged ? './translation-core.js' : '../Sources/MorrowReader/Resources/translation-core.js');

const entry = 'morrow://reader/index.html';
const resourceDirectory = app.isPackaged ? process.resourcesPath : path.join(__dirname, '../Sources/MorrowReader/Resources');
const directions = {
  automaticToChinese: ['auto', 'zh'], chineseToEnglish: ['zh', 'en'], englishToChinese: ['en', 'zh'], automaticToEnglish: ['auto', 'en'],
};
const pdfAssets = /^\/node_modules\/pdfjs-dist\/(?:build\/pdf(?:\.worker)?\.mjs|web\/(?:pdf_viewer\.(?:mjs|css)|images\/[\w-][\w.-]*)|(?:cmaps|standard_fonts|wasm|iccs)\/[\w-][\w.-]*)$/;
const appAssets = new Set(['/index.html', '/reader.css', '/reader.mjs', '/pdf.mjs', '/navigation.mjs']);
const maxResponseSize = 2 * 1024 * 1024;
let window;
let workspace;
let windowLoaded = false;
let pendingFiles = process.argv.slice(1);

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

async function translate(provider, direction, text) {
  if (!Object.hasOwn(core.providers, provider) || !Object.hasOwn(directions, direction)) return { error: 'unavailable' };
  if (!workspace.state.approved.includes(provider)) return { error: 'notApproved' };
  if (typeof text !== 'string' || !text.trim()) return { error: 'invalidResponse' };
  const request = core.request(provider, text.trim(), ...directions[direction]);
  if (request.error) return request;
  const { url, method, headers, body } = request.value;
  try {
    const response = await fetch(url, { method, headers, body, redirect: 'error', signal: AbortSignal.timeout(40000) });
    const error = core.statusFailure(response.status);
    if (error || !response.body || Number(response.headers.get('content-length')) > maxResponseSize) {
      await response.body?.cancel();
      return { error: error ?? 'invalidResponse' };
    }
    const chunks = [];
    let length = 0;
    for await (const chunk of response.body) {
      length += chunk.length;
      if (length > maxResponseSize) return { error: 'invalidResponse' };
      chunks.push(chunk);
    }
    return core.parse(provider, Buffer.concat(chunks).toString('utf8'));
  } catch (error) { return { error: error.name === 'TimeoutError' ? 'timeout' : 'unavailable' }; }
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

function bindIPC() {
  const handlers = {
    async restore() { return { ...await workspace.restore(), providers: core.providers }; },
    open: chooseFiles,
    drop: paths => openPaths(Array.isArray(paths) ? paths.slice(0, 30) : []),
    sample: () => openPaths([path.join(resourceDirectory, 'Reading Sample.pdf')]),
    recent: id => workspace.reopen(id),
    refresh: id => workspace.refresh(id),
    recordOpened: id => workspace.recordOpened(id),
    clearRecent: () => workspace.clearRecent(),
    readRange,
    outline: id => workspace.outline(id),
    saveOutline: (id, items) => workspace.saveOutline(id, items),
    approve: provider => Object.hasOwn(core.providers, provider) ? workspace.approve(provider) : [],
    translate,
    copy: text => { if (typeof text === 'string' && text.length <= maxResponseSize) clipboard.writeText(text); },
  };
  for (const [name, handler] of Object.entries(handlers)) ipcMain.handle(`reader:${name}`, fromReader(handler));
  ipcMain.on('reader:session', fromReader((ids, active) => { if (Array.isArray(ids)) workspace.setSession(ids, active); }));
  ipcMain.on('reader:forget', fromReader(id => workspace.forget(id)));
  ipcMain.on('reader:view', fromReader((id, view) => workspace.setView(id, view)));
  ipcMain.on('reader:preferences', fromReader(value => {
    if (!value || typeof value !== 'object') return;
    const { provider, direction, sidebar, navigation, leftWidth, rightWidth } = value;
    workspace.setPreferences({
      provider: Object.hasOwn(core.providers, provider) ? provider : 'bilibili',
      direction: Object.hasOwn(directions, direction) ? direction : 'automaticToChinese',
      sidebar: sidebar !== false, navigation: navigation === 'pages' ? 'pages' : 'outline',
      leftWidth: Number.isFinite(leftWidth) ? Math.min(380, Math.max(155, leftWidth)) : 214,
      rightWidth: Number.isFinite(rightWidth) ? Math.min(530, Math.max(240, rightWidth)) : 310,
    });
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
    show: false, backgroundColor: '#e8ebef', autoHideMenuBar: true,
    icon: path.join(resourceDirectory, 'MorrowReaderIcon.png'),
    webPreferences: { preload: path.join(__dirname, 'preload.cjs'), sandbox: true, contextIsolation: true, nodeIntegration: false } });
  window.webContents.on('will-navigate', event => event.preventDefault());
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.session.setPermissionRequestHandler((_contents, _permission, callback) => callback(false));
  window.webContents.session.setPermissionCheckHandler(() => false);
  window.once('ready-to-show', () => window?.show());
  window.on('closed', () => { window = null; windowLoaded = false; });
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
    createWindow();
  });
}
