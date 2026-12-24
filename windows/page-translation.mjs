export class PageTranslation {
  constructor({ readPage, splitText, translate, onUpdate }) {
    Object.assign(this, { readPage, splitText, translate, onUpdate });
    this.cache = new Map();
    this.documents = new WeakMap();
    this.nextDocumentId = 0;
    this.current = null;
    this.visible = [];
    this.active = new Map();
  }

  key(document, page, providers, direction) {
    if (!this.documents.has(document)) this.documents.set(document, ++this.nextDocumentId);
    return JSON.stringify([this.documents.get(document), page, providers, direction]);
  }

  entry(options, page) {
    const key = this.key(options.document, page, options.providers, options.direction);
    let entry = this.cache.get(key);
    if (!entry) {
      entry = { key, page, options, blocks: null, loading: false, readVersion: 0, readError: null };
      this.cache.set(key, entry);
    } else {
      this.cache.delete(key);
      this.cache.set(key, entry);
      entry.options = options;
    }
    return entry;
  }

  pages(options) {
    return [...new Set([options.page, ...(options.visible ?? [])])];
  }

  focus(options) {
    this.visible = this.pages(options).map(page => this.entry(options, page));
    this.current = this.visible[0];
    for (const other of this.cache.values()) {
      if (!this.visible.includes(other) && !this.isPrefetch(other)) this.cancel(other);
    }
    for (const entry of this.visible) this.start(entry);
    this.pump();
    this.trim();
  }

  pauseForFocus(options) {
    const keys = this.pages(options).map(page => this.key(options.document, page, options.providers, options.direction));
    if (this.current?.key === keys[0] && this.visible.length === keys.length && this.visible.every(entry => keys.includes(entry.key))) {
      if (!options.prefetch) {
        this.current.options = options;
        for (const other of this.cache.values()) if (!this.visible.includes(other)) this.cancel(other);
        this.emit(this.current);
      }
      return;
    }
    this.current = null;
    this.visible = [];
    for (const entry of this.cache.values()) if (!keys.includes(entry.key)) this.cancel(entry);
  }

  start(entry) {
    if (!entry.blocks && !entry.loading && !entry.readError) {
      entry.loading = true;
      const version = ++entry.readVersion;
      Promise.resolve().then(() => this.readPage(entry.options.document, entry.page)).then(blocks => {
        if (entry.readVersion !== version) return;
        const maximumLength = Math.min(...entry.options.providers.map(provider => provider.maximumLength));
        entry.blocks = this.splitText(blocks, maximumLength).map(block => ({ ...block, state: entry.options.providers.length ? 'pending' : 'error', ...(entry.options.providers.length ? {} : { error: 'No translation provider available' }) }));
        entry.loading = false;
        this.pump();
      }).catch(error => {
        if (entry.readVersion !== version) return;
        entry.loading = false;
        entry.readError = String(error?.message || error || 'Unable to read page');
        this.pump();
      });
    }
  }

  pump() {
    const entry = this.current;
    if (!entry) return;
    let pending = 0;
    for (const page of this.visible) {
      if (page.loading) break;
      if (!page.blocks) continue;
      this.dispatch(page);
      pending += page.blocks.filter(block => block.state === 'pending').length;
    }
    if (pending) {
      const background = [...this.active.values()].filter(request => !this.visible.includes(request.entry) && !request.controller.signal.aborted);
      for (const request of background.slice(0, pending)) this.cancelRequest(request);
    } else if (entry.options.prefetch && entry.page < entry.options.document.numPages && !this.visible.some(page => page.loading)) {
      const next = this.entry(entry.options, entry.page + 1);
      this.start(next);
      if (next.blocks) this.dispatch(next);
      this.trim();
    }
    this.emit(entry);
  }

  dispatch(entry) {
    for (const provider of entry.options.providers) {
      if (this.active.size >= 2) break;
      if (this.active.has(provider.id)) continue;
      const block = entry.blocks.find(item => item.state === 'pending');
      if (!block) break;
      this.request(entry, block, provider);
    }
  }

  request(entry, block, provider) {
    const controller = new AbortController();
    const request = { entry, block, controller };
    block.state = 'active';
    this.active.set(provider.id, request);
    const work = Promise.resolve().then(() => {
      if (controller.signal.aborted) return null;
      return this.translate(provider.id, entry.options.direction, block.text, controller.signal, partial => {
        if (controller.signal.aborted || this.active.get(provider.id) !== request) return;
        block.partial = partial;
        if (this.visible.includes(entry)) this.emit(this.current);
      });
    });
    work.then(result => {
      if (controller.signal.aborted) return;
      delete block.partial;
      if (result && typeof result.value === 'string') {
        block.translation = result.value;
        block.state = 'done';
      } else {
        if (result?.partial) block.partial = result.partial;
        block.error = typeof result?.error === 'string' ? result.error : 'Translation failed';
        block.state = 'error';
      }
    }).catch(error => {
      if (!controller.signal.aborted) {
        block.error = String(error?.message || error || 'Translation failed');
        block.state = 'error';
      }
    }).finally(() => {
      if (this.active.get(provider.id) === request) this.active.delete(provider.id);
      this.pump();
    });
  }

  isPrefetch(entry) {
    const current = this.current;
    return Boolean(current && current.options.prefetch && current.page < current.options.document.numPages &&
      entry.key === this.key(current.options.document, current.page + 1, current.options.providers, current.options.direction));
  }

  status(entry) {
    const blocks = (entry.blocks || []).map(({ state, ...block }) => block);
    const done = entry.blocks?.filter(block => block.state === 'done' || block.state === 'error').length || 0;
    let phase = 'translating';
    if (entry.loading || (!entry.blocks && !entry.readError)) phase = 'loading';
    else if (entry.readError || entry.blocks.some(block => block.state === 'error')) phase = 'error';
    else if (!entry.blocks.length) phase = 'empty';
    else if (done === entry.blocks.length) phase = 'ready';
    return { page: entry.page, phase, blocks, done, total: blocks.length };
  }

  emit(entry) {
    if (!entry || entry !== this.current) return;
    let prefetch = null;
    if (entry.options.prefetch && entry.page < entry.options.document.numPages) {
      const key = this.key(entry.options.document, entry.page + 1, entry.options.providers, entry.options.direction);
      const next = this.cache.get(key);
      if (next) {
        const { page, phase, done, total } = this.status(next);
        prefetch = { page, phase, done, total };
      }
    }
    const neighbors = this.visible.slice(1).map(page => this.status(page));
    this.onUpdate({ ...this.status(entry), neighbors, prefetch });
  }

  cancel(entry) {
    entry.readVersion++;
    entry.loading = false;
    for (const request of this.active.values()) {
      if (request.entry === entry) this.cancelRequest(request);
    }
  }

  cancelRequest(request) {
    delete request.block.partial;
    request.block.state = 'pending';
    request.controller.abort();
  }

  retry() {
    if (!this.current) return;
    for (const entry of this.visible) {
      entry.readError = null;
      for (const block of entry.blocks || []) {
        if (block.state === 'error' && entry.options.providers.length) {
          delete block.error;
          delete block.partial;
          block.state = 'pending';
        }
      }
      this.start(entry);
    }
    this.pump();
  }

  stop() {
    for (const entry of this.cache.values()) this.cancel(entry);
    this.current = null;
    this.visible = [];
  }

  invalidate() {
    this.stop();
    this.cache.clear();
  }

  trim() {
    while (this.cache.size > 12) {
      const entry = [...this.cache.values()].find(item => !this.visible.includes(item) && !this.isPrefetch(item));
      if (!entry) break;
      this.cancel(entry);
      this.cache.delete(entry.key);
    }
  }
}
