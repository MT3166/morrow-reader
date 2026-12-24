import { loadDocument, makeViewer, OPS } from './pdf.mjs';
import { detectOutline, thumbnailList } from './navigation.mjs';
import { clearRestoredSelection, findSelection, rememberSelection, showPageSelection, showSelection } from './selection.mjs';
import { readPageText, splitPageText } from './page-text.mjs';
import { PageTranslation } from './page-translation.mjs';
import { LayoutPage, textPaintingFilter } from './page-layout.mjs';

const api = window.reader;
const $ = id => document.getElementById(id);
const byId = new Map();
const tabs = [];
const prefs = { sidebar: true, navigation: 'outline', leftWidth: 214, rightWidth: 310,
  provider: 'bilibili', direction: 'automaticToChinese' };
let active = null;
let displayed = null;
let initialized = false;
let ready = false;
let providers = {};
const providerStates = new Map();
const pageProviderStates = new Map();
const pageOptions = { enabled: false, prefetch: false, secondary: '', rightWidth: null };
let pageView = 'layout';
const sheets = new Map();
let visiblePages = [];
let focusedPage;
let mirroredTop = 0;
let pageTimer;
let translationRequestId = 0;
const progressHandlers = new Map();
api.onTranslationProgress((id, text) => progressHandlers.get(id)?.(text));
const translatedScroll = $('translated-page-scroll');
const pageTranslation = new PageTranslation({
  readPage: readPageText, splitText: splitPageText, translate: requestPageBlock, onUpdate: renderTranslatedPage,
});
const sampleSentence = 'Reading is a way of paying attention.';
let editingProvider;
let recent = [];
let noticeTimer;
let selectionTimer;
let passwordRequest;
let editing;
let navigationCleanup;
let searchOpen = false;
let currentNavigation = [];
const pdfContainer = $('pdf-container');
const navContent = $('navigation-content');
const zoom = $('zoom');
const pageField = $('page');
const { events, links, viewer } = makeViewer(pdfContainer);
const layoutFilter = textPaintingFilter(OPS);

const icons = {
  plus: 'M8 3v10M3 8h10', minus: 'M3 8h10', close: 'm4 4 8 8m0-8-8 8',
  sidebar: 'M2 3h12v10H2zM6 3v10', search: 'M11 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0Zm-1 3 3.5 3.5',
  up: 'm4 10 4-4 4 4', down: 'm4 6 4 4 4-4', history: 'M3 4.5a5.5 5.5 0 1 1-.5 6M2 2.5v3.3h3.5M8 4.8V8l2 1.3',
  edit: 'm3 10-.5 3.5 3.5-.5 7-7-3-3-7 7Zm5.6-5.6 3 3',
  folder: 'M1.5 12.5V4h5l1.5 1.5h6v7zM2 12.5l2-5h10.5l-1.5 5',
  file: 'M4 1.8h5l3 3v9.4H4zM9 1.8v3h3M6 8h4M6 10.5h4',
  list: 'M5.5 4h8m-8 4h8m-8 4h8M2.5 4h.2m-.2 4h.2m-.2 4h.2',
  pages: 'M2 2h5v5H2zm7 0h5v5H9zM2 9h5v5H2zm7 0h5v5H9z',
  book: 'M8 4.5c-2-1.4-4-1.8-6-1v8.6c2-.8 4-.4 6 .9 2-1.3 4-1.7 6-.9V3.5c-2-.8-4-.4-6 1zm0 0V13',
  scan: 'M2.5 6V2.5H6m4 0h3.5V6m0 4v3.5H10m-4 0H2.5V10M5 8h6',
  translate: 'M1.5 3.8h7M5 2v1.8m2 0c-.6 3.2-2.4 5.4-5 6.4m1-4.5c.9 2 2.3 3.4 4 4.2M8 14l3.1-7.5 3.2 7.5m-5.4-2.3h4.5',
  gear: 'M6.8 2h2.4l.5 1.7 1.5.8 1.7-.4 1.2 2.1-1.2 1.3v1.7l1.2 1.3-1.2 2.1-1.7-.4-1.5.8-.5 1.7H6.8l-.5-1.7-1.5-.8-1.7.4-1.2-2.1 1.2-1.3V7.5L1.9 6.2l1.2-2.1 1.7.4 1.5-.8zM9.8 8.4a1.8 1.8 0 1 1-3.6 0 1.8 1.8 0 1 1 3.6 0',
  arrow: 'M3 5h10m-3-3 3 3-3 3M13 11H3m3-3-3 3 3 3',
  copy: 'M6 5h7.5v9H6zm-2 6H2.5V2h7.5v1.5',
  refresh: 'M13 6a5.2 5.2 0 1 0 .1 4M13 2.5V6H9.5',
  login: 'M9 2.5h4.5v11H9M2 8h8m-3-3 3 3-3 3',
  profile: 'M8 8a2.7 2.7 0 1 0 0-5.4A2.7 2.7 0 0 0 8 8Zm-5 5.5v-1c0-1.7 2-3 5-3s5 1.3 5 3v1',
  lock: 'M3.5 7h9v6.5h-9zm2-1V4.5a2.5 2.5 0 0 1 5 0V6M8 9.7v1.2',
  alert: 'M8 2 1.8 13.5h12.4zM8 6.2v3m0 1.8v.1',
  text: 'M3 3.5h10M3 6.5h8M3 9.5h10M3 12.5h6',
};

function icon(element, name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  const path = document.createElementNS(svg.namespaceURI, 'path');
  svg.setAttribute('viewBox', '0 0 16 16');
  svg.setAttribute('aria-hidden', 'true');
  svg.classList.add('reader-icon');
  path.setAttribute('d', icons[name]);
  svg.append(path);
  element.prepend(svg);
}

function setActionLabel(button, label, name) {
  const text = button.querySelector('span');
  if (text && text.textContent !== label) text.textContent = label;
  const path = button.querySelector('svg path');
  if (path && name && path.getAttribute('d') !== icons[name]) path.setAttribute('d', icons[name]);
}

function iconButton(name, label, handler) {
  const button = document.createElement('button');
  button.className = 'icon-button';
  button.title = label;
  button.setAttribute('aria-label', label);
  icon(button, name);
  button.addEventListener('click', handler);
  return button;
}

for (const element of document.querySelectorAll('[data-icon]')) icon(element, element.dataset.icon);

function notify(message) {
  const box = $('notice');
  clearTimeout(noticeTimer);
  box.textContent = message;
  box.hidden = false;
  noticeTimer = setTimeout(() => { box.hidden = true; }, 5500);
}

function saveSession() {
  if (initialized) api.session(tabs.map(tab => tab.id), active?.id ?? null);
}

function updateMenuState() {
  api.menuState({ tabCount: tabs.length, canUseDocument: ready, dialogOpen: Boolean(document.querySelector('dialog[open]')) });
}

const dialogs = document.querySelectorAll('dialog');
const dialogObserver = new MutationObserver(updateMenuState);
for (const dialog of dialogs) dialogObserver.observe(dialog, { attributes: true, attributeFilter: ['open'] });

function renderTabs() {
  updateMenuState();
  const element = $('tabs');
  const focused = element.contains(document.activeElement);
  const previous = element.scrollLeft;
  element.replaceChildren();
  for (const tab of tabs) {
    const wrapper = document.createElement('div');
    wrapper.className = `tab${tab === active ? ' active' : ''}`;
    wrapper.setAttribute('role', 'presentation');
    const button = document.createElement('button');
    button.className = 'tab-name';
    button.id = `tab-${tab.id}`;
    button.title = `${tab.name} (${tab.directory})`;
    const label = document.createElement('span');
    label.textContent = tab.name;
    icon(button, 'file');
    button.append(label);
    button.setAttribute('role', 'tab');
    button.setAttribute('aria-controls', 'reading');
    button.setAttribute('aria-selected', String(tab === active));
    button.tabIndex = tab === active ? 0 : -1;
    button.addEventListener('click', () => activate(tab));
    const close = iconButton('close', `关闭 ${tab.name}`, () => closeTab(tab));
    wrapper.addEventListener('contextmenu', event => {
      event.preventDefault();
      api.tabContextMenu(tab.id, Math.round(event.clientX), Math.round(event.clientY));
    });
    wrapper.append(button, close);
    element.append(wrapper);
  }
  element.scrollLeft = previous;
  if (active) {
    const button = $(`tab-${active.id}`);
    button.parentElement.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    if (focused) button.focus({ preventScroll: true });
    $('reading').setAttribute('aria-labelledby', button.id);
  } else {
    $('reading').removeAttribute('aria-labelledby');
    if (focused) $('open').focus();
  }
}

function addFiles(files, explicit = false) {
  let last;
  for (const file of files) {
    if (!byId.has(file.id)) {
      const tab = { ...file, text: '', result: null, page: 1, outline: null, chapters: [], request: 0, selection: null };
      if (tab.sample && prefs.direction.endsWith('Chinese')) {
        tab.text = sampleSentence;
        tab.selectionPage = 1;
        tab.sampleTranslation = true;
        tab.restoreSelection = true;
      }
      tabs.push(tab);
      byId.set(tab.id, tab);
    }
    last = byId.get(file.id);
    if (explicit && !last.sample) last.recordInHistory = true;
  }
  return last;
}

function receive({ files, failed }) {
  const last = addFiles(files, true);
  if (last?.pdf && !last.sample) touchRecent(last);
  if (last) activate(last);
  if (failed && !last) notify('无法打开选中的 PDF。文件可能已移动或无读取权限。');
  else if (failed) notify('部分文件无法打开。');
}

function touchRecent(tab) {
  void api.recordOpened(tab.id).then(entries => { recent = entries; renderRecent(); });
}

function activate(tab) {
  if (tab === active) return;
  captureView();
  if (selectionTimer) captureSelection();
  clearTimeout(selectionTimer);
  selectionTimer = null;
  getSelection()?.removeAllRanges();
  clearRestoredSelection();
  if (pageOptions.enabled) stopPageTranslation();
  if (passwordRequest) {
    passwordRequest = null;
    $('password-dialog').close();
  }
  if ($('outline-dialog').open) $('outline-dialog').close();
  hideSearch();
  ready = false;
  displayed = null;
  viewer.setDocument(null);
  links.setDocument(null);
  active = tab;
  renderTabs();
  updateDocument();
  renderNavigation();
  renderTranslation();
  saveSession();
  if (!tab) return;
  if (tab.pdf) mount(tab);
  else if (tab.password) showPassword(tab);
  else if (!tab.error && !tab.opening) void startDocument(tab);
  tab.restoreSelection = Boolean(tab.selection || tab.sampleTranslation);
  if (!pageOptions.enabled && tab.text && !tab.sampleTranslation && tab.result?.key !== translationKey()) void translate(tab);
}

function closeTab(tab) {
  if (tab.selectionRequest) api.cancelSelection(tab.selectionRequest);
  const index = tabs.indexOf(tab);
  if (index < 0) return;
  tabs.splice(index, 1);
  byId.delete(tab.id);
  if (tab === active) activate(tabs[index] ?? tabs[index - 1] ?? null);
  else { renderTabs(); saveSession(); }
  api.forget(tab.id);
  tab.outlineAbort?.abort();
  void tab.task?.destroy().catch(() => {});
}

function failDocument(tab, error) {
  tab.error = error;
  tab.password = null;
  tab.opening = false;
  tab.pdf = null;
  if (tab === active) {
    ready = false;
    if (pageOptions.enabled) stopPageTranslation();
    clearRestoredSelection();
    viewer.setDocument(null);
    links.setDocument(null);
    displayed = null;
    if ($('password-dialog').open) $('password-dialog').close();
    updateDocument();
    renderNavigation();
    renderTranslation();
  }
  const task = tab.task;
  tab.task = null;
  void task?.destroy().catch(() => {});
}

async function startDocument(tab) {
  tab.opening = true;
  tab.error = '';
  tab.pdf = null;
  const attempt = tab.openAttempt = (tab.openAttempt ?? 0) + 1;
  if (tab === active) updateDocument();
  try {
    const task = await loadDocument(tab, () => {
      if (byId.get(tab.id) !== tab || tab.openAttempt !== attempt) return;
      failDocument(tab, '文件读取中断。请检查文件是否仍可访问。');
    });
    if (byId.get(tab.id) !== tab) { await task.destroy(); return; }
    tab.task = task;
    task.onPassword = (resolve, code) => {
      tab.password = { resolve, code };
      if (tab === active) showPassword(tab);
    };
    const pdf = await task.promise;
    if (byId.get(tab.id) !== tab || tab.task !== task) return;
    tab.pdf = pdf;
    tab.outline = null;
    tab.opening = false;
    tab.password = null;
    if (tab.recordInHistory) touchRecent(tab);
    if (tab === active) mount(tab);
  } catch (error) {
    if (byId.get(tab.id) !== tab || tab.openAttempt !== attempt || !tab.opening) return;
    failDocument(tab, error.name === 'InvalidPDFException' ? '文件不是有效的 PDF，或内容已损坏。' : '请检查文件是否仍可读取。');
  }
}

function mount(tab) {
  displayed = tab;
  pdfContainer.hidden = false;
  links.setDocument(tab.pdf);
  viewer.setDocument(tab.pdf);
  viewer.pagesPromise?.catch(() => {
    if (displayed === tab && !ready) failDocument(tab, '无法呈现页面。请重新读取 PDF。');
  });
}

function showPassword(tab) {
  passwordRequest = tab;
  $('password').value = '';
  $('password-message').textContent = tab.password.code === 2 ? '密码有误，请重新输入。' : `${tab.name} 需要密码才能打开。`;
  if (!$('password-dialog').open) $('password-dialog').showModal();
  $('password').focus();
}

function cancelPassword() {
  const tab = passwordRequest;
  if (!tab) return;
  failDocument(tab, '此文件需要密码。重新读取可再次输入密码。');
}

$('password-form').addEventListener('submit', event => {
  event.preventDefault();
  if (!passwordRequest?.password) return;
  const { resolve } = passwordRequest.password;
  passwordRequest.password = null;
  passwordRequest = null;
  const value = $('password').value;
  $('password-dialog').close();
  resolve(value);
});
$('password-dialog').addEventListener('close', () => {
  if (!$('password-dialog').open) { passwordRequest = null; $('password').value = ''; }
});
$('password-dialog').addEventListener('cancel', event => { event.preventDefault(); cancelPassword(); });
$('password-cancel').addEventListener('click', cancelPassword);
$('retry-document').addEventListener('click', async () => {
  const tab = active;
  if (!tab || tab.opening) return;
  tab.opening = true;
  try {
    const file = await api.refresh(tab.id);
    if (byId.get(tab.id) !== tab) return;
    if (!file || file.id !== tab.id) {
      if (tab === active) notify('无法重新读取。请从文件所在位置重新打开。');
      return;
    }
    tab.size = file.size;
    void startDocument(tab);
  } catch {
    if (tab === active) notify('无法重新读取。请检查文件访问权限。');
  } finally {
    if (tab.error) tab.opening = false;
  }
});

function updateDocument() {
  updateMenuState();
  $('document-status').hidden = Boolean(active);
  $('loading-status').hidden = !active || ready || Boolean(active.error);
  $('error-status').hidden = !active?.error;
  $('document-error').textContent = active?.error ?? '';
  pdfContainer.hidden = !displayed;
  for (const id of ['page', 'zoom', 'find-toggle']) $(id).disabled = !ready;
  updateReaderControls();
}

function updateReaderControls() {
  const total = ready ? displayed.pdf.numPages : 0;
  const page = total ? viewer.currentPageNumber : 1;
  if (document.activeElement !== pageField) pageField.value = total ? page : '';
  $('page-count').textContent = total ? `/ ${total}` : '/ —';
  $('previous-page').disabled = page <= 1;
  $('next-page').disabled = page >= total;
  $('zoom-out').disabled = !ready || viewer.currentScale <= 0.15;
  $('zoom-in').disabled = !ready || viewer.currentScale >= 4;
  if (!ready) { zoom.value = 'page-width'; return; }
  const value = viewer.currentScaleValue;
  zoom.querySelector('[data-custom]')?.remove();
  if (value !== 'page-width' && ![...zoom.options].some(option => option.value === value)) {
    const custom = new Option(`${Math.round(viewer.currentScale * 100)}%`, value);
    custom.dataset.custom = '';
    zoom.append(custom);
  }
  zoom.value = value;
}

function captureView(location) {
  if (!ready || !displayed) return;
  if (!location) { viewer.update(); return; }
  const { pageNumber: page, left, top } = location;
  const view = { page, left, top, zoom: viewer.currentScaleValue };
  displayed.view = view;
  api.view(displayed.id, view);
}

events.on('pagesinit', async () => {
  if (!displayed || viewer.pdfDocument !== displayed.pdf) return;
  const tab = displayed;
  const pdf = tab.pdf;
  const saved = tab.view;
  const page = Math.min(saved?.page ?? 1, pdf.numPages);
  const destination = page === saved?.page ? [null, { name: 'XYZ' }, saved.left, saved.top, null] : null;
  try {
    const pdfPage = await pdf.getPage(page);
    if (displayed !== tab || viewer.pdfDocument !== pdf) return;
    const pageView = viewer.getPageView(page - 1);
    if (!pageView.pdfPage) pageView.setPdfPage(pdfPage);
    viewer.currentPageNumber = page;
    viewer.currentScaleValue = saved?.zoom ?? 'page-width';
    if (destination) viewer.scrollPageIntoView({ pageNumber: page, destArray: destination,
      ignoreDestinationZoom: true, allowNegativeOffset: true });
  } catch {
    if (displayed === tab && viewer.pdfDocument === pdf) failDocument(tab, '无法呈现页面。请重新读取 PDF。');
    return;
  }
  ready = true;
  updateDocument();
  viewer.update();
  renderNavigation();
  if (!tab.outline && !tab.outlineLoading) void loadOutline(tab);
});
events.on('updateviewarea', ({ location }) => {
  captureView(location);
  if (ready && pageOptions.enabled) syncVisiblePages();
});
events.on('pagechanging', ({ pageNumber }) => {
  if (!displayed) return;
  displayed.page = pageNumber;
  updateReaderControls();
  updateNavigationCurrent();
});
events.on('scalechanging', () => { if (ready) updateReaderControls(); });
events.on('textlayerrendered', ({ pageNumber }) => {
  if (pageOptions.enabled) return;
  const tab = displayed;
  if (!tab?.restoreSelection) return;
  if (!tab.selection && tab.sampleTranslation && pageNumber === 1) tab.selection = findSelection(pdfContainer, 1, sampleSentence);
  if (!tab.selection) return;
  const { start, end } = tab.selection;
  if (pageNumber < start.page || pageNumber > end.page) return;
  if (start.page !== end.page) showPageSelection(pdfContainer, tab.selection);
  else if (showSelection(pdfContainer, tab.selection)) tab.restoreSelection = false;
});

function goToPage(raw) {
  if (!ready) return;
  const page = Number(raw);
  if (Number.isInteger(page) && page > 0) links.goToPage(Math.min(page, displayed.pdf.numPages));
  pageField.value = viewer.currentPageNumber;
}
function setZoom(value, pointer) {
  if (!ready) return;
  const page = pointer?.target.closest('.page');
  const before = page?.getBoundingClientRect();
  captureView();
  viewer.currentScaleValue = value;
  if (before?.width && before.height) {
    const after = page.getBoundingClientRect();
    const x = (pointer.clientX - before.left) / before.width;
    const y = (pointer.clientY - before.top) / before.height;
    pdfContainer.scrollBy(after.left + x * after.width - pointer.clientX,
      after.top + y * after.height - pointer.clientY);
  }
  captureView();
  updateReaderControls();
}
const zoomFactor = 1.2;
function stepZoom(step, pointer) {
  if (!ready) return;
  const value = viewer.currentScale * zoomFactor ** step;
  const scale = Math.min(4, Math.max(0.15, Math.round(value * 100) / 100));
  if (scale !== viewer.currentScale) setZoom(String(scale), pointer);
}
zoom.addEventListener('change', () => setZoom(zoom.value));
$('zoom-in').addEventListener('click', () => stepZoom(1));
$('zoom-out').addEventListener('click', () => stepZoom(-1));
let wheelDelta = 0;
translatedScroll.addEventListener('wheel', event => {
  if (!ready || !pageOptions.enabled || event.shiftKey || !event.deltaY) return;
  if (event.ctrlKey) { zoomWheel(event); return; }
  if (pdfContainer.scrollHeight <= pdfContainer.clientHeight) return;
  event.preventDefault();
  const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? pdfContainer.clientHeight : 1;
  pdfContainer.scrollBy(0, event.deltaY * unit);
}, { passive: false });

pdfContainer.addEventListener('wheel', zoomWheel, { passive: false });
function zoomWheel(event) {
  if (!event.ctrlKey) { wheelDelta = 0; return; }
  event.preventDefault();
  if (!ready) return;
  const unit = event.deltaMode === 1 ? 3 : event.deltaMode === 2 ? 1 : 100;
  if (Math.sign(wheelDelta) !== Math.sign(event.deltaY)) wheelDelta = 0;
  wheelDelta += event.deltaY / unit;
  const steps = Math.trunc(wheelDelta);
  if (!steps) return;
  wheelDelta -= steps;
  stepZoom(-steps, event);
}
$('previous-page').addEventListener('click', () => goToPage(viewer.currentPageNumber - 1));
$('next-page').addEventListener('click', () => goToPage(viewer.currentPageNumber + 1));
pageField.addEventListener('change', () => goToPage(pageField.value));
pageField.addEventListener('keydown', event => { if (event.key === 'Enter') { goToPage(pageField.value); pageField.blur(); } });

function setSearch(open) {
  searchOpen = open;
  $('find-bar').hidden = !open;
  $('find-toggle').setAttribute('aria-expanded', String(open));
  if (open) { $('find').focus(); $('find').select(); }
}
function hideSearch() {
  if (!searchOpen) return;
  setSearch(false);
  $('find').value = '';
  $('find-count').textContent = '';
  doFind('', false, '');
  events.dispatch('findbarclose', { source: $('find') });
}
function doFind(type, previous = false, query = $('find').value) {
  events.dispatch('find', { source: $('find'), type, query, caseSensitive: false, entireWord: false,
    highlightAll: true, findPrevious: previous, matchDiacritics: false });
}
for (const event of ['updatefindmatchescount', 'updatefindcontrolstate']) {
  events.on(event, ({ state, matchesCount }) => {
    if (!searchOpen) return;
    $('find-count').textContent = state === 3 ? '查找中…' : `${matchesCount.current} / ${matchesCount.total}`;
  });
}
$('find-toggle').addEventListener('click', () => searchOpen ? hideSearch() : setSearch(true));
$('find').addEventListener('input', () => doFind(''));
$('find').addEventListener('keydown', event => { if (event.key === 'Enter') doFind('again', event.shiftKey); });
$('find-previous').addEventListener('click', () => doFind('again', true));
$('find-next').addEventListener('click', () => doFind('again'));
$('find-close').addEventListener('click', () => { hideSearch(); pdfContainer.focus(); });

async function loadOutline(tab) {
  const pdf = tab.pdf;
  tab.outlineLoading = true;
  try {
    const outline = await pdf.getOutline();
    if (outline?.length) await resolveOutlinePages(pdf, outline);
    const chapters = outline?.length ? [] : await api.outline(tab.id);
    if (tab.pdf === pdf) { tab.outline = outline ?? []; tab.chapters = chapters; }
  } catch { if (tab.pdf === pdf) tab.outline = []; }
  finally {
    tab.outlineLoading = false;
    if (tab === active) renderNavigation();
  }
}

async function resolveOutlinePages(pdf, items, depth = 0) {
  for (const item of items) {
    try {
      const dest = typeof item.dest === 'string' ? await pdf.getDestination(item.dest) : item.dest;
      const target = dest?.[0];
      if (Number.isInteger(target)) item.page = target + 1;
      else if (target) item.page = (pdf.cachedPageNumber(target) ?? (await pdf.getPageIndex(target)) + 1);
    } catch { /* keep the title when a destination cannot be resolved */ }
    if (depth < 32 && item.items?.length) await resolveOutlinePages(pdf, item.items, depth + 1);
  }
}

function outlineList(tab, items, isCustom, depth = 0) {
  const list = document.createElement('ul');
  list.className = 'outline-list';
  items.forEach((item, index) => {
    const entry = document.createElement('li');
    const row = document.createElement('div');
    row.className = 'outline-item';
    const link = document.createElement('button');
    link.className = 'outline-link';
    const text = document.createElement('span');
    text.textContent = item.title;
    link.append(text);
    row.append(link);
    entry.append(row);
    if (item.page) {
      const number = document.createElement('span');
      number.className = 'outline-page';
      number.textContent = item.page;
      link.append(number);
      link.dataset.page = item.page;
    }
    if (isCustom) {
      link.addEventListener('click', () => { tab.selectedOutline = item; goToPage(item.page); updateNavigationCurrent(); });
      const edit = iconButton('edit', `编辑 ${item.title}`, () => editChapter(tab, index));
      edit.classList.add('outline-edit');
      row.append(edit);
    } else {
      const children = depth < 32 && item.items?.length ? outlineList(tab, item.items, false, depth + 1) : null;
      let toggle;
      if (children) {
        tab.expandedOutline ??= new Set();
        children.hidden = !tab.expandedOutline.has(item);
        const expand = () => {
          children.hidden = !children.hidden;
          toggle.setAttribute('aria-expanded', String(!children.hidden));
          toggle.setAttribute('aria-label', `${children.hidden ? '展开' : '收起'} ${item.title} 子目录`);
          toggle.querySelector('svg').style.rotate = children.hidden ? '-90deg' : '0deg';
          if (children.hidden) tab.expandedOutline.delete(item);
          else tab.expandedOutline.add(item);
          updateNavigationCurrent();
        };
        toggle = iconButton('down', `${children.hidden ? '展开' : '收起'} ${item.title} 子目录`, expand);
        toggle.classList.add('outline-toggle');
        toggle.setAttribute('aria-expanded', String(!children.hidden));
        if (children.hidden) toggle.querySelector('svg').style.rotate = '-90deg';
        row.prepend(toggle);
        entry.append(children);
      }
      link.disabled = !item.dest && !toggle;
      link.addEventListener('click', () => {
        if (!item.dest) { toggle?.click(); return; }
        tab.selectedOutline = item;
        void links.goToDestination(item.dest).catch(() => notify('无法跳转到这个章节。'));
        updateNavigationCurrent();
      });
    }
    if (item.page) link.outlineItem = item;
    list.append(entry);
  });
  return list;
}

function navigationMode() {
  return pageOptions.enabled ? pageOptions.navigation : prefs.navigation;
}

function updateNavigationCurrent() {
  const page = active?.page;
  let current;
  if (navigationMode() === 'outline') {
    const visible = currentNavigation.filter(element => !element.closest('[hidden]'));
    const selected = active?.selectedOutline;
    current = visible.find(element => element.outlineItem === selected && selected?.page === page) ??
      visible.find(element => Number(element.dataset.page) === page) ??
      visible.filter(element => Number(element.dataset.page) < page)
        .reduce((best, element) => !best || Number(element.dataset.page) >= Number(best.dataset.page) ? element : best, null);
  } else {
    current = currentNavigation.find(element => Number(element.dataset.page) === page);
  }
  for (const element of currentNavigation) {
    if (element === current) element.setAttribute('aria-current', 'page');
    else element.removeAttribute('aria-current');
  }
}

function renderNavigation() {
  navigationCleanup?.();
  navigationCleanup = null;
  currentNavigation = [];
  navContent.replaceChildren();
  const tab = active;
  const outlineMode = navigationMode() === 'outline';
  const custom = ready && outlineMode && tab.outline && !tab.outline.length;
  $('mode-outline').setAttribute('aria-pressed', String(outlineMode));
  $('mode-pages').setAttribute('aria-pressed', String(!outlineMode));
  $('outline-tools').hidden = !custom;
  $('generate-outline').disabled = Boolean(tab?.outlineAbort);
  $('add-outline').disabled = Boolean(tab?.outlineAbort);
  setActionLabel($('generate-outline'), tab?.outlineAbort ? '识别中…' : tab?.chapters.length ? '重新生成' : '生成目录',
    tab?.outlineAbort || tab?.chapters.length ? 'refresh' : 'list');
  if ($('navigation').hidden) return;
  let message;
  if (!ready) message = '打开 PDF 后即可导航。';
  else if (!outlineMode) {
    const thumbnails = thumbnailList(tab.pdf, navContent, goToPage);
    navigationCleanup = thumbnails.dispose;
    currentNavigation = thumbnails.buttons;
    currentNavigation[tab.page - 1]?.scrollIntoView({ block: 'nearest' });
  } else if (!tab.outline) message = '正在读取目录…';
  else if (tab.outline.length) {
    navContent.append(outlineList(tab, tab.outline, false));
    currentNavigation = [...navContent.querySelectorAll('[data-page]')];
  }
  else if (tab.chapters.length) {
    navContent.append(outlineList(tab, tab.chapters, true));
    currentNavigation = [...navContent.querySelectorAll('[data-page]')];
  } else message = '此 PDF 没有内置目录。';
  if (message) {
    const note = document.createElement('p');
    note.className = 'navigation-note';
    note.textContent = message;
    navContent.append(note);
  }
  updateNavigationCurrent();
}

function editChapter(tab, index = -1) {
  if (!ready || !tab.pdf) return;
  editing = { tab, index };
  $('outline-dialog-title').textContent = index < 0 ? '添加章节' : '编辑章节';
  $('outline-title').value = tab.chapters[index]?.title ?? '';
  $('outline-title').setCustomValidity('');
  $('outline-page').value = tab.chapters[index]?.page ?? viewer.currentPageNumber;
  $('outline-page').max = tab.pdf.numPages;
  $('outline-delete').hidden = index < 0;
  $('outline-dialog').showModal();
}

function saveChapters(tab) {
  tab.chapters.sort((a, b) => a.page - b.page);
  void api.saveOutline(tab.id, tab.chapters).then(saved => {
    if (!saved && tab === active) notify('目录未保存。请确认 PDF 和本地存储仍可访问。');
  }).catch(() => {
    if (tab === active) notify('目录未保存。请确认 PDF 和本地存储仍可访问。');
  });
  if (tab === active) renderNavigation();
}

$('outline-form').addEventListener('submit', event => {
  event.preventDefault();
  if (!editing) return;
  const title = $('outline-title').value.trim();
  if (!title) {
    $('outline-title').setCustomValidity('请输入章节标题。');
    $('outline-title').reportValidity();
    return;
  }
  const { tab, index } = editing;
  const item = { title, page: Number($('outline-page').value) };
  if (index < 0) tab.chapters.push(item);
  else tab.chapters[index] = item;
  saveChapters(tab);
  $('outline-dialog').close();
});
$('outline-title').addEventListener('input', () => $('outline-title').setCustomValidity(''));
$('outline-delete').addEventListener('click', () => {
  if (!editing || editing.index < 0) return;
  editing.tab.chapters.splice(editing.index, 1);
  saveChapters(editing.tab);
  $('outline-dialog').close();
});
$('outline-cancel').addEventListener('click', () => $('outline-dialog').close());
$('outline-dialog').addEventListener('close', () => { editing = null; });
$('add-outline').addEventListener('click', () => editChapter(active));
$('generate-outline').addEventListener('click', async () => {
  const tab = active;
  if (!tab?.pdf || tab.outlineAbort) return;
  if (tab.chapters.length && !window.confirm('重新生成目录会替换此 PDF 已保存的章节。继续吗？')) return;
  const controller = new AbortController();
  tab.outlineAbort = controller;
  renderNavigation();
  try {
    const items = await detectOutline(tab.pdf, controller.signal);
    if (controller.signal.aborted) return;
    if (items.length) { tab.chapters = items; saveChapters(tab); }
    else if (tab === active) notify('未识别到章节。可以手动添加。');
  } catch {
    if (!controller.signal.aborted && tab === active) notify('无法生成目录。可以手动添加章节。');
  } finally {
    tab.outlineAbort = null;
    if (tab === active) renderNavigation();
  }
});

function layout() {
  const width = $('workspace').clientWidth;
  const { sidebar, leftWidth, rightWidth } = pageOptions.enabled ? pageOptions : prefs;
  const slots = sidebar ? 14 : 7;
  const paneSpace = width - slots - 300;
  const left = sidebar ? Math.min(leftWidth, paneSpace - 240) : 0;
  const rightMax = paneSpace - left;
  const preferredRight = rightWidth ?? (width - slots - left) / 2;
  const right = Math.min(preferredRight, rightMax);
  $('workspace').style.setProperty('--left-width', `${left}px`);
  $('workspace').style.setProperty('--right-width', `${right}px`);
  $('workspace').classList.toggle('navigation-hidden', !sidebar);
  $('navigation').hidden = !sidebar;
  $('left-divider').hidden = !sidebar;
  $('toggle-navigation').setAttribute('aria-pressed', String(sidebar));
  $('toggle-navigation').title = sidebar ? '隐藏导航栏' : '显示导航栏';
  for (const [id, minimum, maximum, value] of [
    ['left-divider', 155, Math.min(380, paneSpace - right), left], ['right-divider', 240, rightMax, right],
  ]) {
    $(id).setAttribute('aria-valuemin', minimum);
    $(id).setAttribute('aria-valuemax', maximum);
    $(id).setAttribute('aria-valuenow', Math.round(value));
  }
}

function resizeDivider(id, isLeft) {
  const element = $(id);
  const key = isLeft ? 'leftWidth' : 'rightWidth';
  const direction = isLeft ? 1 : -1;
  const current = () => Number(element.getAttribute('aria-valuenow'));
  function move(value) {
    const min = Number(element.getAttribute('aria-valuemin'));
    const max = Number(element.getAttribute('aria-valuemax'));
    const width = Math.round(Math.min(Math.max(min, max), Math.max(min, value)));
    if (pageOptions.enabled) pageOptions[key] = width;
    else prefs[key] = width;
    layout();
  }
  let drag;
  element.addEventListener('pointerdown', event => {
    if (event.button !== 0) return;
    event.preventDefault();
    element.setPointerCapture(event.pointerId);
    element.classList.add('resizing');
    drag = { x: event.clientX, width: current() };
  });
  element.addEventListener('pointermove', event => { if (drag) move(drag.width + direction * (event.clientX - drag.x)); });
  element.addEventListener('lostpointercapture', () => {
    drag = null;
    element.classList.remove('resizing');
    api.preferences(prefs);
  });
  element.addEventListener('keydown', event => {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
    event.preventDefault();
    move(current() + (event.key === 'ArrowLeft' ? -10 : 10) * direction);
    api.preferences(prefs);
  });
}
resizeDivider('left-divider', true);
resizeDivider('right-divider', false);
window.addEventListener('resize', layout);
let resizeFrame;
new ResizeObserver(() => {
  cancelAnimationFrame(resizeFrame);
  resizeFrame = requestAnimationFrame(() => {
    if (!ready || !pdfContainer.clientWidth) return;
    if (viewer.currentScaleValue === 'page-width') setZoom('page-width');
    else if (pageOptions.enabled) viewer.update();
  });
}).observe(pdfContainer);
for (const mode of ['outline', 'pages']) $(`mode-${mode}`).addEventListener('click', () => {
  if (navigationMode() === mode) return;
  if (pageOptions.enabled) pageOptions.navigation = mode;
  else prefs.navigation = mode;
  api.preferences(prefs);
  renderNavigation();
});
$('toggle-navigation').addEventListener('click', () => {
  const options = pageOptions.enabled ? pageOptions : prefs;
  options.sidebar = !options.sidebar;
  layout();
  api.preferences(prefs);
  renderNavigation();
});

function renderRecent() {
  const list = $('recent-list');
  list.replaceChildren();
  $('recent-clear').disabled = !recent.length;
  if (!recent.length) {
    const empty = document.createElement('p');
    empty.className = 'muted';
    empty.textContent = '没有最近打开的文件。';
    list.append(empty);
  }
  const names = recent.map(file => file.name.toLowerCase());
  for (const file of recent) {
    const button = document.createElement('button');
    button.title = `${file.name} (${file.directory})`;
    icon(button, 'file');
    const details = document.createElement('span');
    details.className = 'recent-file';
    const label = document.createElement('span');
    label.className = 'recent-name';
    label.textContent = file.name;
    details.append(label);
    button.append(details);
    const name = file.name.toLowerCase();
    if (names.indexOf(name) !== names.lastIndexOf(name)) {
      const directory = document.createElement('span');
      directory.className = 'recent-directory';
      directory.textContent = file.directory;
      details.append(directory);
    }
    button.addEventListener('click', () => reopenRecent(file.id));
    list.append(button);
  }
}
function setRecent(open) {
  $('recent-menu').hidden = !open;
  $('recent-toggle').setAttribute('aria-expanded', String(open));
  if (open) ($('recent-list').querySelector('button') ?? $('recent-toggle')).focus();
  else if ($('recent-menu').contains(document.activeElement)) $('recent-toggle').focus();
}
async function reopenRecent(id) {
  setRecent(false);
  const opened = await api.recent(id);
  if (opened) receive({ files: [opened], failed: 0 });
  else notify('找不到此文件。请从新位置重新打开。');
}
async function clearRecent() {
  await api.clearRecent();
  recent = [];
  renderRecent();
}
$('recent-toggle').addEventListener('click', () => setRecent($('recent-menu').hidden));
$('recent-clear').addEventListener('click', clearRecent);
document.addEventListener('pointerdown', event => {
  if (!$('recent-menu').hidden && !$('recent-menu').contains(event.target) && !$('recent-toggle').contains(event.target)) setRecent(false);
});

const translationErrors = {
  gatewayTimeout: '翻译网关超时，请缩短文本或稍后重试。', busy: '翻译服务繁忙，请稍后重试。',
  interrupted: '翻译连接中断，译文未完成。', modelUnavailable: '模型不可用，请在服务配置中切换模型。',
  tooLong: '选区太长，请少选一些文字。', blocked: '服务拒绝了请求，可以重试或切换服务。',
  rateLimit: '服务已达请求上限，请稍后重试。', invalidResponse: '服务没有返回可用的译文。',
  authentication: '服务未通过认证。请检查密钥或更新登录会话。', timeout: '翻译请求超时，请重试。',
  unavailable: '服务暂时不可用，可以重试或切换服务。', unsupportedLanguage: '服务不支持当前翻译方向。',
  missingConfiguration: '请先完成服务配置。', invalidEndpoint: '请输入 HTTPS 服务地址或本机 HTTP 地址。',
  invalidCredentials: '请检查密钥、模型名称和区域的格式。', secureStorage: '无法访问 Windows 加密存储。',
  signInRequired: '请登录豆包。会话过期时需重新登录。',
};
const translationKey = () => `${prefs.provider}/${prefs.direction}`;
const errorMessage = code => translationErrors[code] ?? translationErrors.unavailable;

async function requestPageBlock(provider, direction, text, signal, onProgress) {
  if (signal.aborted || !pageOptions.enabled) return { error: 'canceled' };
  const id = ++translationRequestId;
  progressHandlers.set(id, onProgress);
  const cancel = () => api.cancelPageBlock(id);
  signal.addEventListener('abort', cancel, { once: true });
  try {
    const result = await api.translatePageBlock(id, provider, direction, text);
    if (!signal.aborted && result?.error === 'signInRequired') showDoubaoSignInRequired();
    return result;
  }
  finally { progressHandlers.delete(id); signal.removeEventListener('abort', cancel); }
}

function selectedPageProviders() {
  return [...new Set([prefs.provider, pageOptions.secondary])].filter(id => Object.hasOwn(providers, id));
}

async function readPageProviderStatus(id) {
  const pending = api.pageProviderStatus(id);
  pageProviderStates.set(id, { pending });
  renderPagePermissions();
  let status;
  try { status = await pending; } catch { status = { error: 'unavailable' }; }
  if (pageProviderStates.get(id)?.pending === pending) pageProviderStates.set(id, status);
}

function renderPagePermissions() {
  const permissions = $('page-permissions');
  permissions.replaceChildren();
  if (!pageOptions.enabled) return;
  for (const id of selectedPageProviders()) {
    const status = pageProviderStates.get(id);
    if (status?.approved) continue;
    const card = document.createElement('section');
    card.className = 'consent';
    const description = document.createElement('p');
    const provider = providers[id];
    description.textContent = status?.host
      ? `允许 ${provider.name} 接收屏幕内可见页面的全文。开启预翻译后，也会发送下一页的文字。`
      : status?.pending || !status ? `正在检查 ${provider.name}…`
        : `${provider.name}。${errorMessage(status.error)}`;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'primary-button icon-label';
    if (status?.host) {
      button.textContent = `允许发送到 ${status.host}`;
      icon(button, 'lock');
      button.addEventListener('click', async () => {
        button.disabled = true;
        try { pageProviderStates.set(id, await api.approvePage(id, status.endpoint)); }
        catch { pageProviderStates.set(id, { error: 'unavailable' }); }
        renderPagePermissions();
        queuePageTranslation();
      });
      card.append(description, button);
    } else if (status?.error && (provider.isConfigurable || provider.signIn)) {
      button.textContent = provider.signIn ? '登录豆包' : `配置 ${provider.name}`;
      icon(button, provider.signIn ? 'login' : 'gear');
      button.addEventListener('click', () => configureProvider(id));
      card.append(description, button);
    } else card.append(description);
    permissions.append(card);
  }
  permissions.hidden = !permissions.childElementCount;
}

function pageMessage(message) {
  $('page-message').textContent = message;
  $('page-message').hidden = !message;
  $('translated-page-progress').textContent = '';
  renderPagePrefetch(null);
  $('page-retry-bar').hidden = true;
  updateLayoutStatus();
}

function updateLayoutStatus() {
  const sheet = sheets.get(viewer.currentPageNumber);
  const status = sheet?.textStatus || sheet?.status;
  const note = $('page-layout-status');
  const message = sheet?.translationError ?? {
    empty: '本页没有可提取的文字。扫描页需要先进行 OCR。',
    unreadable: '无法提取本页文字。可以重新读取本页。',
    partial: '部分译文放不进原位置，或无法定位。可在「文字重排」中阅读。',
    error: '无法绘制原版式。已显示文字重排。',
  }[status] ?? '';
  if (note.textContent !== message) note.textContent = message;
  note.hidden = !message;
}

function createSheet(page) {
  const element = $('translation-sheet').content.firstElementChild.cloneNode(true);
  element.dataset.pageNumber = page;
  element.setAttribute('aria-label', '第 ' + page + ' 页译文');
  const article = element.querySelector('article');
  article.textContent = '正在准备译文…';
  const sheet = { element, article };
  sheets.set(page, sheet);
  const track = $('translated-pages');
  const next = [...track.children].find(child => Number(child.dataset.pageNumber) > page);
  track.insertBefore(element, next ?? null);
  if (pageView === 'layout') {
    sheet.layout = new LayoutPage({ frame: element.querySelector('.page-layout'), canvas: element.querySelector('canvas'),
      layer: element.querySelector('.page-layout-layer'), filter: layoutFilter, onStatus(status) {
        sheet.status = status;
        article.hidden = status !== 'error';
        if (status === 'error' && sheet.result) renderArticle(article, sheet.result);
        updateLayoutStatus();
      } });
    void sheet.layout.open(active.pdf, page);
  }
  return sheet;
}

function removeSheet(page) {
  const sheet = sheets.get(page);
  sheet.layout?.clear();
  sheet.element.remove();
  sheets.delete(page);
}

function syncVisiblePages(force = false) {
  const { views, ids } = viewer._getVisiblePages();
  if (!views.length) return;
  const pages = [...ids];
  const changed = pages.length !== visiblePages.length || pages.some((page, i) => page !== visiblePages[i]);
  visiblePages = pages;
  for (const page of sheets.keys()) if (!ids.has(page)) removeSheet(page);
  const track = $('translated-pages');
  track.style.width = pdfContainer.scrollWidth + 'px';
  track.style.height = pdfContainer.scrollHeight - pdfContainer.clientHeight + translatedScroll.clientHeight + 'px';
  for (const { id, view, x, y } of views) {
    const sheet = sheets.get(id) ?? createSheet(id);
    sheet.top = y;
    const style = sheet.element.style;
    style.top = y + 'px';
    style.height = view.div.clientHeight + 'px';
    style.left = x + 'px';
    style.width = view.div.clientWidth + 'px';
  }
  syncScroll();
  if (force || changed || viewer.currentPageNumber !== focusedPage) queuePageTranslation();
}

function syncScroll() {
  if (!ready || !pageOptions.enabled) return;
  translatedScroll.scrollTop = pdfContainer.scrollTop;
  mirroredTop = translatedScroll.scrollTop;
  for (const sheet of sheets.values()) {
    const { article, top } = sheet;
    if (article.hidden || article.scrollHeight <= article.clientHeight) continue;
    const height = article.clientHeight;
    const viewport = pdfContainer.clientHeight;
    const start = Math.max(0, top - viewport / 2);
    const end = Math.min(pdfContainer.scrollHeight - viewport, top + height - viewport / 2);
    const progress = Math.max(0, Math.min(1, (mirroredTop - start) / Math.max(1, end - start)));
    article.scrollTop = progress * (article.scrollHeight - height);
  }
}

pdfContainer.addEventListener('scroll', syncScroll);
translatedScroll.addEventListener('scroll', () => {
  if (!ready || !pageOptions.enabled || translatedScroll.scrollTop === mirroredTop) return;
  pdfContainer.scrollTop = translatedScroll.scrollTop;
});

for (const view of ['layout', 'reflow']) $('page-view-' + view).addEventListener('click', () => {
  if (pageView === view) return;
  pageView = view;
  for (const option of ['layout', 'reflow']) $('page-view-' + option).setAttribute('aria-pressed', String(option === view));
  for (const page of sheets.keys()) removeSheet(page);
  if (ready) syncVisiblePages(true);
});

function renderPagePrefetch(prefetch) {
  const indicator = $('translated-page-prefetch');
  const status = prefetch && {
    loading: '准备中', translating: `预翻译中 ${prefetch.done} / ${prefetch.total}`,
    ready: '已就绪', empty: '无文字', error: '预翻译未完成',
  }[prefetch.phase];
  const text = status ? `第 ${prefetch.page} 页${status}` : '';
  if (indicator.textContent !== text) indicator.textContent = text;
  indicator.hidden = !text;
}

function renderTranslatedPage(result) {
  const { page, phase, blocks, done, total, prefetch, neighbors } = result;
  if (!pageOptions.enabled || !ready || page !== viewer.currentPageNumber) return;
  $('translated-page-title').textContent = `第 ${page} 页译文`;
  const progress = $('translated-page-progress');
  progress.textContent = phase === 'translating' || (phase === 'error' && done < total) ? `翻译中 ${done} / ${total}` : '';
  renderPagePrefetch(prefetch);
  const pages = [result, ...neighbors];
  $('page-retry-bar').hidden = !pages.some(item => item.phase === 'error');
  setActionLabel($('page-retry'), blocks.length ? '重试失败的段落' : '重新读取本页');
  for (const item of pages) {
    const sheet = sheets.get(item.page);
    if (!sheet) continue;
    sheet.result = item;
    const failed = item.blocks.find(block => block.error);
    sheet.translationError = failed ? errorMessage(failed.error) : null;
    sheet.textStatus = !item.blocks.length && item.phase === 'error' ? 'unreadable' : item.phase === 'empty' ? 'empty' : null;
    sheet.layout?.update(item.blocks.map(block => block.partial ? { ...block, translation: block.partial } : block));
    if (!sheet.article.hidden) renderArticle(sheet.article, item);
  }
  updateLayoutStatus();
}

function renderArticle(article, { phase, blocks }) {
  if (!blocks.length) {
    const message = phase === 'empty' ? '本页没有可提取的文字。扫描页需要先进行 OCR。'
      : phase === 'error' ? '无法读取本页文字。' : '正在读取本页文字…';
    if (article.textContent !== message) article.textContent = message;
    return;
  }
  if (article.firstChild?.nodeType === Node.TEXT_NODE) article.replaceChildren();
  const top = Math.max(article.getBoundingClientRect().top, translatedScroll.getBoundingClientRect().top);
  const anchor = [...article.children].find(child => child.getBoundingClientRect().bottom > top);
  const before = anchor?.getBoundingClientRect().top;
  for (const [index, block] of blocks.entries()) {
    const tag = block.kind === 'heading' ? 'h4' : 'p';
    const previous = article.children[index];
    let element = previous;
    if (element?.localName !== tag) {
      element = document.createElement(tag);
      element.dir = 'auto';
      if (previous) previous.replaceWith(element);
      else article.append(element);
    }
    const text = block.error ? `${errorMessage(block.error)}\n${block.partial ?? block.text}` : block.translation ?? block.partial ?? block.text;
    element.classList.toggle('muted', block.translation === undefined);
    if (element.textContent !== text) element.textContent = text;
  }
  while (article.children.length > blocks.length) article.lastElementChild.remove();
  if (anchor?.isConnected) article.scrollTop += anchor.getBoundingClientRect().top - before;
}

function stopPageTranslation() {
  clearTimeout(pageTimer);
  pageTranslation.stop();
  $('translated-pages').removeAttribute('style');
  for (const page of sheets.keys()) removeSheet(page);
  visiblePages = [];
  focusedPage = null;
}

function queuePageTranslation() {
  clearTimeout(pageTimer);
  if (!pageOptions.enabled) return;
  focusedPage = viewer.currentPageNumber;
  if (!ready || !active?.pdf) { pageMessage('打开 PDF 后即可翻译当前页。'); return; }
  pageMessage('');
  const ids = selectedPageProviders();
  if (!ids.length || ids.some(id => !pageProviderStates.get(id)?.approved)) {
    pageTranslation.stop();
    return;
  }
  const options = { document: active.pdf, page: focusedPage, visible: visiblePages,
    providers: ids.map(id => ({ id, maximumLength: Math.min(providers[id].maximumLength,
      ({ niuTrans: 1666, baidu: 2000 })[id] ?? Infinity) })),
    direction: prefs.direction, prefetch: pageOptions.prefetch };
  pageTranslation.pauseForFocus(options);
  pageTimer = setTimeout(() => pageTranslation.focus(options), 140);
}

function renderPageProviders() {
  const select = $('page-secondary');
  select.replaceChildren(new Option('不使用', ''));
  for (const [id, provider] of Object.entries(providers)) {
    if (id !== prefs.provider) select.append(new Option(provider.name, id));
  }
  if (pageOptions.secondary === prefs.provider) pageOptions.secondary = '';
  select.value = pageOptions.secondary;
  updateProviderButton('configure-secondary', pageOptions.secondary);
}

function updateProviderButton(buttonId, id) {
  const provider = providers[id];
  const button = $(buttonId);
  button.hidden = !provider?.isConfigurable && !provider?.signIn;
  const signedIn = (pageOptions.enabled ? pageProviderStates : providerStates).get(id)?.host;
  setActionLabel(button, provider?.signIn ? (signedIn ? '豆包账户' : '登录豆包') : '配置',
    provider?.signIn ? (signedIn ? 'profile' : 'login') : 'gear');
  button.title = provider?.signIn ? (signedIn ? '打开豆包账户页面' : '在应用内登录豆包') : '配置当前服务';
}

function showDoubaoSignInRequired() {
  for (const [id, provider] of Object.entries(providers)) {
    if (provider.signIn) {
      providerStates.set(id, { error: 'signInRequired' });
      pageProviderStates.set(id, { error: 'signInRequired' });
    }
  }
  renderTranslation();
  renderPagePermissions();
  updateProviderButton('configure-secondary', pageOptions.secondary);
}

async function refreshPageOptions() {
  renderPageProviders();
  const pending = selectedPageProviders().map(id => readPageProviderStatus(id));
  if (ready && pageOptions.enabled) syncVisiblePages(true);
  await Promise.all(pending);
  renderTranslation();
  updateProviderButton('configure-secondary', pageOptions.secondary);
  renderPagePermissions();
  queuePageTranslation();
}

const pageToolbarToggle = $('toggle-page-toolbar');
function setPageToolbarCollapsed(collapsed) {
  $('translation').classList.toggle('toolbar-collapsed', collapsed);
  pageToolbarToggle.setAttribute('aria-expanded', String(!collapsed));
  pageToolbarToggle.title = collapsed ? '展开翻译工具栏' : '收起翻译工具栏';
  pageToolbarToggle.setAttribute('aria-label', pageToolbarToggle.title);
  setActionLabel(pageToolbarToggle, '', collapsed ? 'down' : 'up');
}

pageToolbarToggle.addEventListener('click', () => {
  setPageToolbarCollapsed(pageToolbarToggle.getAttribute('aria-expanded') === 'true');
});

$('exit-page-mode').addEventListener('click', () => $('page-mode').click());
$('page-mode').addEventListener('click', () => {
  captureView();
  pageOptions.enabled = !pageOptions.enabled;
  pageToolbarToggle.hidden = !pageOptions.enabled;
  $('exit-page-mode').hidden = !pageOptions.enabled;
  $('workspace').classList.toggle('immersive', pageOptions.enabled);
  setPageToolbarCollapsed(pageOptions.enabled);
  if (pageOptions.enabled) {
    Object.assign(pageOptions, { sidebar: false, navigation: prefs.navigation, leftWidth: prefs.leftWidth, rightWidth: null });
  }
  api.pageMode(pageOptions.enabled);
  stopPageTranslation();
  layout();
  renderNavigation();
  clearTimeout(selectionTimer);
  selectionTimer = null;
  getSelection()?.removeAllRanges();
  clearRestoredSelection();
  if (pageOptions.enabled) {
    for (const tab of tabs) {
      tab.request++;
      if (tab.result?.pending) tab.result = null;
    }
    void refreshPageOptions();
  } else {
    if (active?.selection && ready) {
      if (active.selection.start.page !== active.selection.end.page) {
        active.restoreSelection = true;
        showPageSelection(pdfContainer, active.selection);
      } else active.restoreSelection = !showSelection(pdfContainer, active.selection);
    }
    const provider = prefs.provider;
    void readProviderStatus(provider).then(() => {
      if (pageOptions.enabled || prefs.provider !== provider) return;
      if (active?.text && !active.sampleTranslation && active.result?.key !== translationKey()) void translate(active);
      else renderTranslation();
    });
  }
  renderTranslation();
  if (ready) {
    if (viewer.currentScaleValue === 'page-width') setZoom('page-width');
    pdfContainer.focus({ preventScroll: true });
    viewer.update();
  }
});
$('page-secondary').addEventListener('change', () => {
  pageOptions.secondary = $('page-secondary').value;
  stopPageTranslation();
  void refreshPageOptions();
});
$('configure-secondary').addEventListener('click', () => configureProvider(pageOptions.secondary));
$('page-prefetch').addEventListener('change', () => {
  pageOptions.prefetch = $('page-prefetch').checked;
  if (!pageOptions.prefetch) renderPagePrefetch(null);
  queuePageTranslation();
});
$('page-retry').addEventListener('click', () => pageTranslation.retry());

async function readProviderStatus(provider) {
  const pending = api.providerStatus(provider);
  providerStates.set(provider, { pending });
  renderTranslation();
  let status;
  try { status = await pending; } catch { status = { error: 'unavailable' }; }
  if (providerStates.get(provider)?.pending === pending) providerStates.set(provider, status);
  return providerStates.get(provider);
}

function renderTranslation() {
  $('page-mode').setAttribute('aria-pressed', String(pageOptions.enabled));
  setActionLabel($('translation-title'), pageOptions.enabled ? '沉浸式翻译' : '划词翻译');
  $('selection-translation').hidden = pageOptions.enabled;
  $('page-translation').hidden = !pageOptions.enabled;
  $('page-options').hidden = !pageOptions.enabled;
  updateProviderButton('configure-provider', prefs.provider);
  if (pageOptions.enabled) {
    if (!ready) pageMessage('打开 PDF 后即可翻译当前页。');
    return;
  }
  const tab = active;
  const text = tab?.text;
  const provider = providers[prefs.provider];
  const status = providerStates.get(prefs.provider);
  $('consent').hidden = !provider || !status || Boolean(status.pending || status.approved || tab?.sampleTranslation);
  $('approve').hidden = !status?.host;
  $('configure-consent').hidden = !status?.error || (!provider?.isConfigurable && !provider?.signIn);
  setActionLabel($('configure-consent'), provider?.signIn ? '登录豆包' : '配置服务', provider?.signIn ? 'login' : 'gear');
  $('consent-description').textContent = status?.host ? `启用 ${provider.name} 后，划选的文字会发送到 ${status.host}。`
    : status?.error === 'secureStorage' || status?.error === 'signInRequired'
      ? errorMessage(status.error) : `配置 ${provider?.name ?? '翻译服务'}后可开始翻译。`;
  $('translation-empty').hidden = Boolean(text);
  $('excerpt').hidden = !text;
  $('excerpt-title').textContent = text ? `原文 · 第 ${tab.selectionPage} 页` : '原文';
  $('excerpt-text').textContent = text ?? '';
  const result = tab?.sampleTranslation ? { value: '阅读是一种留心体察的方式。' }
    : tab?.result?.key === translationKey() ? tab.result : null;
  $('result').hidden = !text || (!status?.approved && !tab?.sampleTranslation) || !result;
  $('result-title').textContent = tab?.sampleTranslation ? '简体中文 · 示例译文'
    : prefs.direction.endsWith('Chinese') ? '简体中文' : '英语';
  const message = result?.pending ? '正在翻译…' : result?.error ? errorMessage(result.error) : '';
  const incomplete = result?.partial && result.error && result.error !== 'interrupted' ? '译文未完成。' : '';
  $('translation-result').textContent = result?.value ?? [result?.partial, incomplete + message].filter(Boolean).join('\n');
  $('copy').hidden = !result?.value;
  $('retry-translation').hidden = !result?.error || result.error === 'tooLong';
}

async function translate(tab) {
  if (pageOptions.enabled) return;
  if (tab.selectionRequest) api.cancelSelection(tab.selectionRequest);
  const { provider, direction } = prefs;
  const key = translationKey();
  const request = ++tab.request;
  tab.result = null;
  const text = tab.text;
  if (!text || !providerStates.get(provider)?.approved) { if (tab === active) renderTranslation(); return; }
  tab.result = { key, pending: true };
  const id = ++translationRequestId;
  tab.selectionRequest = id;
  progressHandlers.set(id, partial => {
    if (request !== tab.request || byId.get(tab.id) !== tab) return;
    tab.result = { key, pending: true, partial };
    if (active === tab) renderTranslation();
  });
  if (tab === active) renderTranslation();
  let result;
  try {
    let context;
    if (provider === 'caiyun' && direction.startsWith('automatic') && text.length < 12 && tab.pdf) {
      try {
        const page = await tab.pdf.getPage(tab.selectionPage);
        const content = await page.getTextContent();
        context = content.items.map(item => item.str ?? '').join(' ').slice(0, 1000);
      } catch { /* use the selection alone */ }
    }
    if (request !== tab.request || byId.get(tab.id) !== tab) return;
    result = await api.translate(provider, direction, text, context, id);
  }
  catch { result = { error: 'unavailable' }; }
  finally {
    progressHandlers.delete(id);
    if (tab.selectionRequest === id) delete tab.selectionRequest;
  }
  if (request !== tab.request || byId.get(tab.id) !== tab) return;
  if (result?.error === 'signInRequired') showDoubaoSignInRequired();
  tab.result = { key, ...result };
  if (tab === active) renderTranslation();
}

function captureSelection() {
  if (!ready || !active || pageOptions.enabled) return;
  const selection = getSelection();
  if (!selection?.rangeCount || selection.isCollapsed) {
    if (active.text) {
      active.selection = null;
      active.restoreSelection = false;
      active.sampleTranslation = false;
      clearRestoredSelection();
      active.text = '';
      void translate(active);
    }
    return;
  }
  const saved = rememberSelection(pdfContainer, selection);
  if (!saved) return;
  clearRestoredSelection();
  const text = selection.toString().replace(/\u00ad/g, '').trim();
  if (!text) return;
  const tab = active;
  const page = saved.start.page;
  tab.selection = saved;
  tab.restoreSelection = false;
  if (text === tab.text && page === tab.selectionPage) return;
  tab.sampleTranslation = false;
  tab.text = text;
  tab.selectionPage = page;
  void translate(tab);
}
function queueSelection() {
  if (pageOptions.enabled) return;
  clearTimeout(selectionTimer);
  selectionTimer = null;
  if (getSelection()?.isCollapsed) {
    captureSelection();
    return;
  }
  selectionTimer = setTimeout(() => { selectionTimer = null; captureSelection(); }, 120);
}
pdfContainer.addEventListener('pointerup', event => { if (event.button === 0 && event.target.closest('.page')) queueSelection(); });
pdfContainer.addEventListener('keyup', event => {
  if (event.shiftKey || event.key.startsWith('Arrow')) queueSelection();
});
document.addEventListener('copy', event => {
  if (pageOptions.enabled || !active?.restoreSelection || !active.selection || active.selection.start.page === active.selection.end.page ||
      !pdfContainer.contains(document.activeElement) || !getSelection()?.isCollapsed || !event.clipboardData) return;
  event.clipboardData.setData('text/plain', active.text);
  event.preventDefault();
});
$('approve').addEventListener('click', async () => {
  const provider = prefs.provider;
  try {
    const status = await api.approve(provider, providerStates.get(provider)?.endpoint);
    providerStates.set(provider, status);
    if (active?.text && !active.sampleTranslation && prefs.provider === provider && status.approved) void translate(active);
    else renderTranslation();
  } catch { notify(errorMessage('unavailable')); }
});
$('retry-translation').addEventListener('click', () => { if (active?.text) void translate(active); });
$('copy').addEventListener('click', async () => {
  const text = $('result').hidden ? '' : $('translation-result').textContent;
  if (!text) return;
  try { await api.copy(text); notify('已复制译文。'); }
  catch { notify('请选中译文后按 Ctrl+C 复制。'); }
});
for (const id of ['provider', 'direction']) $(id).addEventListener('change', async () => {
  prefs[id] = $(id).value;
  api.preferences(prefs);
  const provider = prefs.provider;
  if (active) active.request++;
  if (pageOptions.enabled) {
    stopPageTranslation();
    renderTranslation();
    if (id === 'provider') void refreshPageOptions();
    else if (ready) syncVisiblePages(true);
    return;
  }
  if (id === 'provider') await readProviderStatus(provider);
  if (prefs.provider !== provider || pageOptions.enabled) return;
  if (active?.sampleTranslation && !prefs.direction.endsWith('Chinese')) active.sampleTranslation = false;
  if (active?.text && !active.sampleTranslation) void translate(active);
  else renderTranslation();
});

function configurationFields(id, provider) {
  const fields = [];
  if (provider.allowsEndpoint) fields.push(['endpoint', '服务地址', provider.endpoint || 'https://…']);
  if (provider.usesModel) fields.push(['model', id === 'azureOpenAI' ? '部署名称' : '模型', provider.model]);
  if (provider.requiresAccount) fields.push(['account', { tencent: 'SecretId', transmart: 'Client Key', youdao: '应用 ID（App Key）', youdaoAI: '应用 ID（App Key）' }[id] ?? '应用 ID']);
  if (provider.requiresSecret || provider.hasOptionalSecret) fields.push(['secret',
    id === 'tencent' ? 'SecretKey' :
      ['baidu', 'youdao', 'youdaoAI'].includes(id) ? '应用密钥' : provider.hasOptionalSecret ? 'API 密钥（可选）' : 'API 密钥']);
  if (provider.usesRegion) fields.push(['region', '区域', id === 'tencent' ? 'ap-beijing' : 'eastasia']);
  return fields;
}

const configurationHints = {
  googleBrowser: '请输入你获授权使用的 Google 网页翻译 API 密钥。',
  azureOpenAI: '填写 Azure 资源地址与部署名称。可用资源根地址或 /openai/v1。',
  bilibili: '留空使用默认模型 Index-Translate-35B-A3B。',
};

async function configureProvider(id = prefs.provider) {
  const provider = providers[id];
  if (provider?.signIn) {
    try {
      const result = await api.openDoubaoLogin();
      if (result?.error) notify('无法打开豆包登录页面。请检查网络后重试。');
    } catch { notify('无法打开豆包登录页面。请检查网络后重试。'); }
    return;
  }
  if (!provider?.isConfigurable || $('provider-dialog').open) return;
  let saved;
  try { saved = await api.providerConfiguration(id); }
  catch { saved = { error: 'secureStorage' }; }
  if ((id !== prefs.provider && (!pageOptions.enabled || id !== pageOptions.secondary)) || $('provider-dialog').open) return;
  if (saved.error) { notify(errorMessage(saved.error)); return; }
  editingProvider = id;
  $('provider-dialog-title').textContent = provider.name;
  $('provider-fields').replaceChildren();
  for (const [name, title, placeholder = ''] of configurationFields(id, provider)) {
    const label = document.createElement('label');
    const input = document.createElement('input');
    input.name = name;
    input.type = name === 'secret' ? 'password' : 'text';
    input.placeholder = placeholder;
    input.value = saved.value[name] ?? '';
    input.autocomplete = 'off';
    input.spellcheck = false;
    if (id === 'bilibili' && name === 'model') {
      const list = document.createElement('datalist');
      list.id = 'bilibili-models';
      for (const model of ['Index-Translate-2B', 'Index-Translate-9B', 'Index-Translate-35B-A3B']) {
        list.append(new Option(model, model));
      }
      input.setAttribute('list', list.id);
      $('provider-fields').append(list);
    }
    label.append(title, input);
    $('provider-fields').append(label);
  }
  const hint = ['deepLX', 'transmart', 'hyMT'].includes(id) ? '可填写 HTTPS 地址或本机 HTTP 地址。' : configurationHints[id];
  $('provider-hint').textContent = hint ?? '';
  $('provider-hint').hidden = !hint;
  $('provider-error').hidden = true;
  $('provider-dialog').showModal();
}

for (const id of ['configure-provider', 'configure-consent']) $(id).addEventListener('click', () => configureProvider());
$('provider-cancel').addEventListener('click', () => $('provider-dialog').close());
$('provider-dialog').addEventListener('close', () => {
  if ($('provider-dialog').open) return;
  editingProvider = null;
  $('provider-fields').replaceChildren();
});
$('provider-form').addEventListener('submit', async event => {
  event.preventDefault();
  const provider = editingProvider;
  if (!provider || $('provider-save').disabled) return;
  $('provider-save').disabled = true;
  $('provider-error').hidden = true;
  let status;
  try { status = await api.saveConfiguration(provider, Object.fromEntries(new FormData(event.target))); }
  catch { status = { error: 'secureStorage' }; }
  finally { $('provider-save').disabled = false; }
  if (status.error) {
    if (editingProvider === provider) {
      $('provider-error').textContent = errorMessage(status.error);
      $('provider-error').hidden = false;
    }
    return;
  }
  providerStates.set(provider, status);
  pageTranslation.invalidate();
  for (const tab of tabs) {
    if (!tab.result?.key.startsWith(`${provider}/`)) continue;
    tab.request++;
    tab.result = null;
  }
  if (editingProvider === provider) $('provider-dialog').close();
  if (pageOptions.enabled) { void refreshPageOptions(); return; }
  if (prefs.provider === provider && active?.text && !active.sampleTranslation) void translate(active);
  else renderTranslation();
});

async function pickFiles() { receive(await api.open()); }
async function openSample() { receive(await api.sample()); }
for (const id of ['open', 'home-open']) $(id).addEventListener('click', pickFiles);
$('sample').addEventListener('click', openSample);
const reading = $('reading');
window.addEventListener('dragover', event => {
  if (!event.dataTransfer.types.includes('Files')) return;
  event.preventDefault();
  event.dataTransfer.dropEffect = 'copy';
  reading.classList.add('drop-target');
});
window.addEventListener('dragleave', event => { if (!event.relatedTarget) reading.classList.remove('drop-target'); });
window.addEventListener('drop', event => {
  if (!event.dataTransfer.types.includes('Files')) return;
  event.preventDefault();
  reading.classList.remove('drop-target');
  const files = [...event.dataTransfer.files].filter(file => /\.pdf$/i.test(file.name));
  if (files.length) void api.drop(files).then(receive);
  else notify('请选择 PDF 文件。');
});
$('tabs').addEventListener('keydown', event => {
  if (event.target.getAttribute('role') !== 'tab' || !['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(event.key)) return;
  event.preventDefault();
  if (event.key === 'Home') activate(tabs[0]);
  else if (event.key === 'End') activate(tabs.at(-1));
  else switchTab(event.key === 'ArrowLeft' ? -1 : 1);
});
function switchTab(step) {
  if (tabs.length > 1) activate(tabs[(tabs.indexOf(active) + step + tabs.length) % tabs.length]);
}
const menuCommands = {
  open: pickFiles, recent: reopenRecent, clearRecent, sample: openSample,
  closeTab(id) {
    const tab = id === undefined ? active : byId.get(id);
    if (tab) closeTab(tab);
  },
  find: () => { if (ready) setSearch(true); },
  zoomIn: () => stepZoom(1), zoomOut: () => stepZoom(-1), zoom: setZoom, switchTab,
};
document.addEventListener('keydown', event => {
  if (document.querySelector('dialog[open]')) return;
  if (pageOptions.enabled && ready && !event.altKey && !event.ctrlKey && !event.metaKey &&
      !event.target.closest('input, textarea, select, [contenteditable], [role="menu"], #recent-menu')) {
    const screen = Math.round(pdfContainer.clientHeight * 0.9);
    const distance = { PageDown: screen, PageUp: -screen, ArrowDown: 40, ArrowUp: -40 };
    if (event.key === ' ' && !event.target.closest('button')) distance[' '] = event.shiftKey ? -screen : screen;
    if (Object.hasOwn(distance, event.key)) {
      event.preventDefault();
      pdfContainer.scrollBy(0, distance[event.key]);
      return;
    }
  }
  if (event.key === 'Escape') {
    if (!$('recent-menu').hidden) setRecent(false);
    else if (searchOpen) { hideSearch(); pdfContainer.focus(); }
    else if (pageOptions.enabled && pageToolbarToggle.getAttribute('aria-expanded') === 'true') setPageToolbarCollapsed(true);
    else if (pageOptions.enabled) $('exit-page-mode').click();
    return;
  }
  if (!event.ctrlKey || event.altKey || event.metaKey) return;
  const key = event.key.toLowerCase();
  const commands = { o: 'open', w: 'closeTab', f: 'find', '+': 'zoomIn', '=': 'zoomIn', '-': 'zoomOut', '0': 'zoom', tab: 'switchTab' };
  if (!Object.hasOwn(commands, key) || (event.shiftKey && key === 'w')) return;
  event.preventDefault();
  const value = key === '0' ? '1' : key === 'tab' ? (event.shiftKey ? -1 : 1) : undefined;
  void runMenuCommand(commands[key], value);
});
window.addEventListener('beforeunload', () => { stopPageTranslation(); captureView(); api.flush(); });

async function runMenuCommand(name, value) {
  if (!Object.hasOwn(menuCommands, name) || document.querySelector('dialog[open]')) return;
  try { await menuCommands[name](value); }
  catch { notify('无法执行此操作。'); }
}

async function boot() {
  api.onFiles(receive);
  api.onCommand((name, value) => { void runMenuCommand(name, value); });
  api.onDoubaoSessionChanged(() => { void refreshDoubaoSession(); });
  const restored = await api.restore();
  providers = restored.providers;
  recent = restored.recent;
  Object.assign(prefs, restored.preferences);
  for (const builtIn of [true, false]) {
    const group = document.createElement('optgroup');
    group.label = builtIn ? '内置服务' : '可配置服务';
    for (const [id, provider] of Object.entries(providers)) {
      if (provider.builtIn === builtIn) group.append(new Option(provider.name, id));
    }
    $('provider').append(group);
  }
  $('provider').value = prefs.provider;
  $('direction').value = prefs.direction;
  layout();
  renderRecent();
  const status = readProviderStatus(prefs.provider);
  addFiles(restored.tabs);
  const startupFiles = await api.startupFiles();
  initialized = true;
  if (startupFiles.files.length) receive(startupFiles);
  else if (tabs.length) activate(byId.get(restored.active) ?? tabs[0]);
  else if (restored.showSample) await openSample();
  else { updateDocument(); renderNavigation(); renderTranslation(); saveSession(); }
  if (!startupFiles.files.length && startupFiles.failed) receive(startupFiles);
  if (restored.missing) notify(`${restored.missing} 个上次打开的文件无法访问。`);
  api.ready();
  await status;
  if (active?.text && !active.sampleTranslation && !active.result) void translate(active);
  else renderTranslation();
}
async function refreshDoubaoSession() {
  for (const [id, provider] of Object.entries(providers)) {
    if (!provider.signIn) continue;
    providerStates.delete(id);
    pageProviderStates.delete(id);
    for (const tab of tabs) {
      if (!tab.result?.key.startsWith(`${id}/`)) continue;
      tab.request++;
      tab.result = null;
    }
  }
  pageTranslation.invalidate();
  if (pageOptions.enabled) { await refreshPageOptions(); return; }
  const provider = prefs.provider;
  if (!providers[provider]?.signIn) return;
  const status = await readProviderStatus(provider);
  if (!pageOptions.enabled && prefs.provider === provider && active?.text && !active.sampleTranslation && status?.approved) {
    void translate(active);
  } else renderTranslation();
}
void boot().catch(() => notify('无法恢复阅读窗口。请重新启动应用。'));
