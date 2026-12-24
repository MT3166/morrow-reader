'use strict';

const { contextBridge, ipcRenderer, webUtils } = require('electron');
const invoke = name => (...args) => ipcRenderer.invoke(`reader:${name}`, ...args);
const send = name => (...args) => ipcRenderer.send(`reader:${name}`, ...args);

contextBridge.exposeInMainWorld('reader', {
  restore: invoke('restore'), startupFiles: invoke('startupFiles'), open: invoke('open'), sample: invoke('sample'),
  drop: files => invoke('drop')(files.map(file => webUtils.getPathForFile(file)).filter(Boolean)),
  recent: invoke('recent'), refresh: invoke('refresh'), recordOpened: invoke('recordOpened'), clearRecent: invoke('clearRecent'),
  forget: send('forget'),
  readRange: invoke('readRange'), session: send('session'), view: send('view'), preferences: send('preferences'),
  outline: invoke('outline'), saveOutline: invoke('saveOutline'), approve: invoke('approve'), translate: invoke('translate'), copy: invoke('copy'),
  providerStatus: invoke('providerStatus'), providerConfiguration: invoke('providerConfiguration'), saveConfiguration: invoke('saveConfiguration'),
  openDoubaoLogin: invoke('openDoubaoLogin'), onDoubaoSessionChanged: callback => ipcRenderer.on('reader:doubaoSessionChanged', () => callback()),
  pageMode: send('pageMode'), pageProviderStatus: invoke('pageProviderStatus'), approvePage: invoke('approvePage'),
  translatePageBlock: invoke('translatePageBlock'), cancelPageBlock: send('cancelPageBlock'),
  cancelSelection: send('cancelSelection'),
  onTranslationProgress: callback => ipcRenderer.on('reader:translationProgress', (_event, id, text) => callback(id, text)),
  menuState: send('menuState'), tabContextMenu: send('tabContextMenu'),
  onCommand: callback => ipcRenderer.on('reader:command', (_event, name, value) => callback(name, value)),
  ready: send('ready'), flush: send('flush'), onFiles: callback => ipcRenderer.on('reader:files', (_event, result) => callback(result)),
});
