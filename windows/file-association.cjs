'use strict';

const { execFileSync } = require('node:child_process');
const path = require('node:path');

const progID = 'MorrowReader.PDF';
const classes = 'HKCU\\Software\\Classes';

// Invoke only from an explicit user action in the packaged Windows application.
function registerPDF(executablePath, run = execFileSync) {
  if (typeof executablePath !== 'string' || !path.win32.isAbsolute(executablePath) || /["\r\n\0]/.test(executablePath)) {
    throw new TypeError('An absolute Windows executable path is required');
  }
  const add = (key, name, type, data) => run('reg.exe', [
    'add', key, name === null ? '/ve' : '/v', ...(name === null ? [] : [name]),
    '/t', type, ...(data === null ? [] : ['/d', data]), '/f',
  ], { windowsHide: true });
  add(`${classes}\\${progID}`, null, 'REG_SZ', 'Morrow Reader PDF Document');
  add(`${classes}\\${progID}\\DefaultIcon`, null, 'REG_SZ', `"${executablePath}",0`);
  add(`${classes}\\${progID}\\shell\\open\\command`, null, 'REG_SZ', `"${executablePath}" "%1"`);
  add(`${classes}\\.pdf\\OpenWithProgids`, progID, 'REG_NONE', null);
}

module.exports = { registerPDF };
