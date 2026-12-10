'use strict';

const { cp, mkdir, mkdtemp, rm } = require('node:fs/promises');
const { tmpdir } = require('node:os');
const path = require('node:path');
const { packager } = require('@electron/packager');
const config = require('./package.json');

async function build() {
  const project = path.join(__dirname, '..');
  const stage = await mkdtemp(path.join(tmpdir(), 'morrow-package-'));
  const resources = path.join(project, 'Sources/MorrowReader/Resources');
  const pdfjs = 'node_modules/pdfjs-dist';
  const files = ['package.json', 'main.cjs', 'preload.cjs', 'workspace.cjs', 'index.html', 'reader.css', 'reader.mjs',
    'pdf.mjs', 'navigation.mjs', 'icon.ico'];
  const pdfAssets = ['LICENSE', 'build/pdf.mjs', 'build/pdf.worker.mjs', 'web/pdf_viewer.mjs', 'web/pdf_viewer.css',
    'web/images', 'cmaps', 'standard_fonts', 'wasm', 'iccs'];
  const sources = [
    ...files.map(file => [path.join(__dirname, file), file]),
    ...pdfAssets.map(asset => [path.join(__dirname, pdfjs, asset), path.join(pdfjs, asset)]),
    [path.join(resources, 'translation-core.js'), 'translation-core.js'],
    ...['LICENSE', 'THIRD_PARTY.md'].map(file => [path.join(project, file), file]),
  ];
  try {
    await Promise.all(sources.map(async ([source, name]) => {
      const target = path.join(stage, name);
      await mkdir(path.dirname(target), { recursive: true });
      await cp(source, target, { recursive: true });
    }));
    const builds = await packager({
      dir: stage, out: path.join(project, 'dist', 'windows'), platform: 'win32', arch: 'x64',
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
