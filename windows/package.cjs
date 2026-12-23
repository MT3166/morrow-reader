'use strict';

const { cp, mkdir, mkdtemp, rm, writeFile } = require('node:fs/promises');
const { createRequire } = require('node:module');
const { tmpdir } = require('node:os');
const path = require('node:path');
const { packager } = require('@electron/packager');
const config = require('./package.json');
const { installerAssociationScript } = require('./file-association.cjs');

function updaterDependencies() {
  const root = path.join(__dirname, 'node_modules');
  const modules = new Set();
  function visit(name, resolveFrom) {
    const manifest = resolveFrom.resolve(`${name}/package.json`);
    const directory = path.dirname(manifest);
    if (modules.has(directory)) return;
    if (!directory.startsWith(`${root}${path.sep}`)) throw new Error(`Updater dependency is outside node_modules: ${name}`);
    modules.add(directory);
    const resolveChild = createRequire(manifest);
    for (const dependency of Object.keys(require(manifest).dependencies ?? {})) visit(dependency, resolveChild);
  }
  visit('electron-updater', require);
  return [...modules].map(directory => [directory, path.relative(__dirname, directory)]);
}

async function build() {
  const installer = process.argv.includes('--installer');
  const project = path.join(__dirname, '..');
  const stage = await mkdtemp(path.join(tmpdir(), 'morrow-package-'));
  const resources = path.join(project, 'Sources/MorrowReader/Resources');
  const pdfjs = 'node_modules/pdfjs-dist';
  const files = ['package.json', 'main.cjs', 'preload.cjs', 'workspace.cjs', 'index.html', 'reader.css', 'reader.mjs',
    'pdf.mjs', 'navigation.mjs', 'selection.mjs', 'page-text.mjs', 'page-translation.mjs', 'page-layout.mjs', 'providers.cjs', 'translation-requests.cjs', 'translation-responses.cjs',
    'translation-service.cjs', 'doubao-session.cjs', 'application-menu.cjs', 'file-association.cjs', 'updates.cjs', 'icon.ico'];
  const pdfAssets = ['LICENSE', 'build/pdf.mjs', 'build/pdf.worker.mjs', 'web/pdf_viewer.mjs', 'web/pdf_viewer.css',
    'web/images', 'cmaps', 'standard_fonts', 'wasm', 'iccs'];
  const sources = [
    ...files.map(file => [path.join(__dirname, file), file]),
    ...pdfAssets.map(asset => [path.join(__dirname, pdfjs, asset), path.join(pdfjs, asset)]),
    ...['franc-min', 'trigram-utils', 'n-gram', 'collapse-white-space', 'opencc-js'].map(name => {
      const location = path.join('node_modules', name);
      return [path.join(__dirname, location), location];
    }),
    [path.join(resources, 'translation-core.js'), 'translation-core.js'],
    ...['LICENSE', 'THIRD_PARTY.md'].map(file => [path.join(project, file), file]),
    ...(installer ? updaterDependencies() : []),
  ];
  try {
    await Promise.all(sources.map(async ([source, name]) => {
      const target = path.join(stage, name);
      await mkdir(path.dirname(target), { recursive: true });
      await cp(source, target, { recursive: true });
    }));
    if (installer) {
      const { build: buildInstaller, Platform } = require('electron-builder');
      const publisherName = process.env.MORROW_WINDOWS_PUBLISHER;
      const include = path.join(stage, 'installer.nsh');
      await writeFile(include, installerAssociationScript());
      await buildInstaller({
        projectDir: stage,
        targets: Platform.WINDOWS.createTarget('nsis', require('builder-util').Arch.x64),
        publish: 'never',
        config: {
          appId: 'com.morrowreader.windows', productName: config.productName, executableName: 'MorrowReader',
          electronVersion: config.devDependencies.electron, electronDist: process.env.MORROW_ELECTRON_ZIP_DIR,
          directories: { output: path.resolve(process.env.MORROW_WINDOWS_OUTPUT_DIR || path.join(project, 'dist', 'windows-installer')) },
          artifactName: 'MorrowReader-${version}-windows-${arch}-setup.${ext}',
          asar: true, npmRebuild: false,
          files: ['**/*', '!installer.nsh'],
          extraResources: ['Reading Sample.pdf', 'MorrowReaderIcon.png'].map(file => ({ from: path.join(resources, file), to: file })),
          extraMetadata: { signedUpdates: Boolean(publisherName) },
          publish: { provider: 'github', owner: 'MT3166', repo: 'morrow-reader', channel: 'latest' },
          win: { icon: 'icon.ico', ...(publisherName ? { signtoolOptions: { publisherName }, forceCodeSigning: true } : {}) },
          nsis: { include, oneClick: true, perMachine: false, deleteAppDataOnUninstall: false },
        },
      });
      return;
    }
    const builds = await packager({
      dir: stage, out: process.env.MORROW_WINDOWS_OUTPUT_DIR || path.join(project, 'dist', 'windows'), platform: 'win32', arch: 'x64',
      name: config.productName, executableName: 'MorrowReader', electronVersion: config.devDependencies.electron,
      electronZipDir: process.env.MORROW_ELECTRON_ZIP_DIR,
      extraResource: ['Reading Sample.pdf', 'MorrowReaderIcon.png'].map(file => path.join(resources, file)),
      appVersion: config.version, appCopyright: 'Copyright (c) Morrow Reader contributors',
      icon: path.join(stage, 'icon.ico'), asar: true, prune: false, overwrite: true,
    });
    for (const build of builds) console.log(build);
  } finally {
    await rm(stage, { recursive: true, force: true });
  }
}

build().catch(error => { console.error(error); process.exitCode = 1; });
