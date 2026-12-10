'use strict';

const { contextBridge, ipcRenderer, webUtils } = require('electron');
const invoke = name => (...args) => ipcRenderer.invoke(`reader:${name}`, ...args);
const send = name => (...args) => ipcRenderer.send(`reader:${name}`, ...args);

contextBridge.exposeInMainWorld('reader', {
  restore: invoke('restore'), open: invoke('open'), sample: invoke('sample'),
  drop: files => invoke('drop')(files.map(file => webUtils.getPathForFile(file)).filter(Boolean)),
  recent: invoke('recent'), refresh: invoke('refresh'), recordOpened: invoke('recordOpened'), clearRecent: invoke('clearRecent'),
  forget: send('forget'),
  readRange: invoke('readRange'), session: send('session'), view: send('view'), preferences: send('preferences'),
  outline: invoke('outline'), saveOutline: invoke('saveOutline'), approve: invoke('approve'), translate: invoke('translate'), copy: invoke('copy'),
  ready: send('ready'), flush: send('flush'), onFiles: callback => ipcRenderer.on('reader:files', (_event, result) => callback(result)),
});
