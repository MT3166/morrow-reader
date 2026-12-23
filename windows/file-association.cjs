'use strict';

const { execFileSync } = require('node:child_process');
const path = require('node:path');

const product = 'Morrow Reader';
const progID = 'MorrowReader.PDF';
const classes = 'Software\\Classes';
const capabilities = 'Software\\MorrowReader\\Capabilities';
const registered = 'Software\\RegisteredApplications';
const openWith = classes + '\\.pdf\\OpenWithProgids';
const progKey = classes + '\\' + progID;
const openCommand = '\\shell\\open\\command';
const defaultAppsURL = 'ms-settings:defaultapps?registeredAppUser=' + encodeURIComponent(product);

function associationEntries(executable, filename) {
  const appKey = classes + '\\Applications\\' + filename;
  const command = '"' + executable + '" "%1"';
  const icon = '"' + executable + '",0';
  return [
    [progKey, '', 'Morrow Reader PDF Document'],
    [progKey + '\\DefaultIcon', '', icon],
    [progKey + openCommand, '', command],
    [appKey, 'FriendlyAppName', product],
    [appKey + '\\DefaultIcon', '', icon],
    [appKey + openCommand, '', command],
    [appKey + '\\SupportedTypes', '.pdf', ''],
    [capabilities, 'ApplicationName', product],
    [capabilities, 'ApplicationDescription', 'Read and translate PDF documents'],
    [capabilities, 'ApplicationIcon', icon],
    [capabilities + '\\FileAssociations', '.pdf', progID],
    [openWith, progID, null],
    [registered, product, capabilities],
  ];
}

function registerPDF(executable, run = execFileSync) {
  if (typeof executable !== 'string' || !path.win32.isAbsolute(executable) || /["\r\n\0]/.test(executable)) {
    throw new TypeError('An absolute Windows executable path is required');
  }
  for (const [key, name, value] of associationEntries(executable, path.win32.basename(executable))) {
    run('reg.exe', ['add', 'HKCU\\' + key, ...(name ? ['/v', name] : ['/ve']),
      ...(value === null ? ['/t', 'REG_NONE'] : ['/t', 'REG_SZ', '/d', value]), '/f'], { windowsHide: true });
  }
  run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command',
    "Add-Type -Name Associations -Namespace MorrowReader -MemberDefinition '[DllImport(\"shell32.dll\")] public static extern void SHChangeNotify(int eventId, uint flags, System.IntPtr item1, System.IntPtr item2);'; " +
    '[MorrowReader.Associations]::SHChangeNotify(0x08000000, 0x1000, [IntPtr]::Zero, [IntPtr]::Zero)'], { windowsHide: true });
}

function installerAssociationScript() {
  const filename = '${APP_EXECUTABLE_FILENAME}';
  const executable = '$INSTDIR\\' + filename;
  const appKey = classes + '\\Applications\\' + filename;
  const quote = value => '"' + value.replaceAll('"', '$\\"') + '"';
  const notify = "  System::Call 'shell32::SHChangeNotify(i, i, i, i) v (0x08000000, 0x1000, 0, 0)'";
  const writes = associationEntries(executable, filename).map(([key, name, value]) =>
    '  ' + (value === null ? 'WriteRegNone' : 'WriteRegStr') + ' HKCU ' + [key, name, ...(value === null ? [] : [value])].map(quote).join(' '));
  const installedCommand = quote('"' + executable + '" "%1"');
  return [
    '!macro customInstall', ...writes, notify, '!macroend',
    '!macro customUnInstall',
    '  ${IfNot} ${isUpdated}',
    '    ReadRegStr $R0 HKCU ' + quote(progKey + openCommand) + ' ""',
    '    ${If} $R0 == ' + installedCommand,
    '      DeleteRegValue HKCU ' + [openWith, progID].map(quote).join(' '),
    '      DeleteRegValue HKCU ' + [registered, product].map(quote).join(' '),
    '      DeleteRegKey HKCU ' + quote(capabilities),
    '      DeleteRegKey HKCU ' + quote(progKey),
    '    ${EndIf}',
    '    ReadRegStr $R0 HKCU ' + quote(appKey + openCommand) + ' ""',
    '    ${If} $R0 == ' + installedCommand,
    '      DeleteRegKey HKCU ' + quote(appKey),
    '    ${EndIf}',
    '  ${EndIf}',
    '!macroend', '',
  ].join('\n');
}

module.exports = { registerPDF, installerAssociationScript, defaultAppsURL };
