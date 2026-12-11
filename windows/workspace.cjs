'use strict';

const { createHash } = require('node:crypto');
const { constants, readFileSync, renameSync, writeFileSync } = require('node:fs');
const { open, realpath, stat } = require('node:fs/promises');
const path = require('node:path');

const pathKey = file => process.platform === 'win32' ? file.toLowerCase() : file;
const fileID = file => createHash('sha256').update(pathKey(file)).digest('hex');
const fileLabel = filename => ({ name: path.basename(filename), directory: path.dirname(filename) });
const validZoom = zoom => zoom === 'page-width' || (typeof zoom === 'string' && Number(zoom) >= 0.15 && Number(zoom) <= 4);
const fileRevision = info => `${info.dev}:${info.ino}:${info.size}:${info.mtimeNs}:${info.ctimeNs}`;
const readFlags = constants.O_RDONLY | (constants.O_NONBLOCK ?? 0) | (constants.O_NOFOLLOW ?? 0);

async function digestDocument(document) {
  let file;
  try {
    file = await open(document.filename, readFlags);
    const info = await file.stat({ bigint: true });
    if (!info.isFile() || fileRevision(info) !== document.revision) return null;
    const hash = createHash('sha256');
    for await (const chunk of file.createReadStream({ autoClose: false })) hash.update(chunk);
    return fileRevision(await file.stat({ bigint: true })) === document.revision ? hash.digest('hex') : null;
  } catch { return null; }
  finally { await file?.close().catch(() => {}); }
}

class Workspace {
  constructor(statePath) {
    this.statePath = statePath;
    this.documents = new Map();
    let saved;
    try { saved = JSON.parse(readFileSync(statePath, 'utf8')); } catch { saved = {}; }
    this.state = {
      tabs: [], active: null, recent: [], views: {}, outlines: {}, preferences: {}, approved: [],
      providerConfigurations: {}, sessionCreated: Boolean(saved?.tabs?.length || saved?.recent?.length), ...saved,
    };
  }

  async open(paths, refresh = false) {
    const results = await Promise.all(paths.map(async candidate => {
      if (typeof candidate !== 'string' || !path.isAbsolute(candidate) || path.extname(candidate).toLowerCase() !== '.pdf') return null;
      try {
        const filename = await realpath(candidate);
        const id = fileID(filename);
        let document = refresh ? null : this.documents.get(id);
        if (!document) {
          const info = await stat(filename, { bigint: true });
          const size = Number(info.size);
          if (!info.isFile() || !size || !Number.isSafeInteger(size)) return null;
          document = { filename, size, revision: fileRevision(info) };
          this.documents.set(id, document);
        }
        return { id, size: document.size, ...fileLabel(filename), view: this.state.views[id] ?? null };
      } catch { return null; }
    }));
    return [...new Map(results.filter(Boolean).map(file => [file.id, file])).values()];
  }

  async restore() {
    const recent = this.recent();
    const tabs = await this.open(this.state.tabs);
    const active = tabs.find(file => file.id === this.state.active)?.id ?? tabs[0]?.id ?? null;
    return { tabs, recent, active, missing: this.state.tabs.length - tabs.length, showSample: !this.state.sessionCreated,
      preferences: this.state.preferences, approved: this.state.approved };
  }

  pathFor(id) { return this.documents.get(id)?.filename; }

  async refresh(id) {
    const previous = this.documents.get(id);
    if (!previous) return null;
    const [file] = await this.open([previous.filename], true);
    if (file && previous.sample) this.markSample(file.id);
    return file ?? null;
  }

  markSample(id) {
    const document = this.documents.get(id);
    if (document) document.sample = true;
  }

  recent() {
    return this.state.recent.map(filename => ({ id: fileID(filename), ...fileLabel(filename) }));
  }

  recordOpened(id) {
    const file = this.pathFor(id);
    if (!file || this.documents.get(id).sample) return this.recent();
    this.state.recent = [file, ...this.state.recent.filter(item => pathKey(item) !== pathKey(file))].slice(0, 10);
    this.schedule();
    return this.recent();
  }

  clearRecent() {
    this.state.recent = [];
    this.schedule();
  }

  async reopen(id) {
    const file = this.state.recent.find(item => fileID(item) === id);
    return file ? (await this.open([file]))[0] ?? null : null;
  }

  setSession(ids, active) {
    const documents = [...new Set(ids)].filter(id => {
      const document = this.documents.get(id);
      return document && !document.sample;
    });
    this.state.tabs = documents.map(id => this.pathFor(id));
    this.state.active = documents.includes(active) ? active : null;
    if (documents.length) this.state.sessionCreated = true;
    this.schedule();
  }

  forget(id) { this.documents.delete(id); }

  setView(id, view) {
    const document = this.documents.get(id);
    if (!document || document.sample || !view || !Number.isInteger(view.page) || view.page < 1 ||
        !Number.isFinite(view.left) || !Number.isFinite(view.top) || !validZoom(view.zoom)) return;
    const { page, left, top, zoom } = view;
    this.state.views[id] = { page, left, top, zoom };
    this.schedule();
  }

  async outline(id) {
    const saved = this.state.outlines[id];
    const document = this.documents.get(id);
    if (!saved || !document) return [];
    document.digest ??= digestDocument(document);
    return saved.digest === await document.digest ? saved.items : [];
  }

  async saveOutline(id, items) {
    const document = this.documents.get(id);
    if (!document || !Array.isArray(items) || items.length > 2_000) return false;
    const chapters = items.filter(item => item && typeof item.title === 'string' &&
      item.title.trim() && Number.isInteger(item.page) && item.page > 0)
      .map(({ title, page }) => ({ title: title.trim().slice(0, 160), page }));
    document.digest ??= digestDocument(document);
    const digest = await document.digest;
    if (!digest || (this.documents.has(id) && this.documents.get(id) !== document)) return false;
    this.state.outlines[id] = { digest, items: chapters };
    return this.flush();
  }

  setPreferences(preferences) {
    this.state.preferences = preferences;
    this.schedule();
  }

  approve(provider) {
    if (!this.state.approved.includes(provider)) this.state.approved.push(provider);
    this.schedule();
    return this.state.approved;
  }

  providerConfiguration(provider) {
    const configurations = this.state.providerConfigurations;
    return Object.hasOwn(configurations, provider) ? configurations[provider] : undefined;
  }

  saveProviderConfiguration(provider, ciphertext, revokeApproval) {
    const previous = this.state;
    this.state = {
      ...previous,
      providerConfigurations: { ...previous.providerConfigurations, [provider]: ciphertext },
      approved: revokeApproval ? previous.approved.filter(id => id !== provider) : previous.approved,
    };
    if (this.flush()) return true;
    this.state = previous;
    this.schedule();
    return false;
  }

  schedule() {
    clearTimeout(this.pending);
    this.pending = setTimeout(() => this.flush(), 200);
  }

  flush() {
    clearTimeout(this.pending);
    this.pending = null;
    const temporary = `${this.statePath}.tmp`;
    try {
      writeFileSync(temporary, JSON.stringify(this.state), { mode: 0o600 });
      renameSync(temporary, this.statePath);
      return true;
    } catch (error) {
      console.error(`Could not save reader state (${error.code ?? 'unknown error'}).`);
      return false;
    }
  }
}

module.exports = { Workspace, fileRevision, readFlags };
