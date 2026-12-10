import { loadDocument, makeViewer } from './pdf.mjs';
import { detectOutline, thumbnailList } from './navigation.mjs';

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
let approved = [];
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

const icons = {
  plus: 'M8 3v10M3 8h10', minus: 'M3 8h10', close: 'm4 4 8 8m0-8-8 8',
  sidebar: 'M2 3h12v10H2zM6 3v10', search: 'M11 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0Zm-1 3 3.5 3.5',
  up: 'm4 10 4-4 4 4', down: 'm4 6 4 4 4-4', history: 'M3 4.5a5.5 5.5 0 1 1-.5 6M2 2.5v3.3h3.5M8 4.8V8l2 1.3',
  edit: 'm3 10-.5 3.5 3.5-.5 7-7-3-3-7 7Zm5.6-5.6 3 3',
};

function icon(button, name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  const path = document.createElementNS(svg.namespaceURI, 'path');
  svg.setAttribute('viewBox', '0 0 16 16');
  svg.setAttribute('aria-hidden', 'true');
  path.setAttribute('d', icons[name]);
  svg.append(path);
  button.append(svg);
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

for (const button of document.querySelectorAll('[data-icon]')) icon(button, button.dataset.icon);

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

function renderTabs() {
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
    button.title = tab.name;
    button.textContent = tab.name;
    button.setAttribute('role', 'tab');
    button.setAttribute('aria-controls', 'reading');
    button.setAttribute('aria-selected', String(tab === active));
    button.tabIndex = tab === active ? 0 : -1;
    button.addEventListener('click', () => activate(tab));
    const close = iconButton('close', `关闭 ${tab.name}`, () => closeTab(tab));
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
      const tab = { ...file, text: '', result: null, page: 1, outline: null, chapters: [], request: 0 };
      tabs.push(tab);
      byId.set(tab.id, tab);
    }
    last = byId.get(file.id);
    if (explicit) last.recordInHistory = true;
  }
  return last;
}

function receive({ files, failed }) {
  const last = addFiles(files, true);
  if (last?.pdf) touchRecent(last);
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
  clearTimeout(selectionTimer);
  getSelection()?.removeAllRanges();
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
  if (tab.text && tab.result?.key !== translationKey()) void translate(tab);
}

function closeTab(tab) {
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
    viewer.setDocument(null);
    links.setDocument(null);
    displayed = null;
    if ($('password-dialog').open) $('password-dialog').close();
    updateDocument();
    renderNavigation();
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
events.on('updateviewarea', ({ location }) => captureView(location));
events.on('pagechanging', ({ pageNumber }) => {
  if (!displayed) return;
  displayed.page = pageNumber;
  updateReaderControls();
  updateNavigationCurrent();
});
events.on('scalechanging', () => { if (ready) updateReaderControls(); });

function goToPage(raw) {
  if (!ready) return;
  const page = Number(raw);
  if (Number.isInteger(page) && page > 0) links.goToPage(Math.min(page, displayed.pdf.numPages));
  pageField.value = viewer.currentPageNumber;
}
function setZoom(value) {
  if (!ready) return;
  captureView();
  viewer.currentScaleValue = value;
  captureView();
  updateReaderControls();
}
function stepZoom(step) {
  if (!ready) return;
  const value = step > 0 ? viewer.currentScale * 1.2 : viewer.currentScale / 1.2;
  setZoom(String(Math.min(4, Math.max(0.15, Math.round(value * 100) / 100))));
}
zoom.addEventListener('change', () => setZoom(zoom.value));
$('zoom-in').addEventListener('click', () => stepZoom(1));
$('zoom-out').addEventListener('click', () => stepZoom(-1));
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
    const chapters = outline?.length ? [] : await api.outline(tab.id);
    if (tab.pdf === pdf) { tab.outline = outline ?? []; tab.chapters = chapters; }
  } catch { if (tab.pdf === pdf) tab.outline = []; }
  finally {
    tab.outlineLoading = false;
    if (tab === active) renderNavigation();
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
    if (isCustom) {
      const number = document.createElement('span');
      number.className = 'outline-page';
      number.textContent = item.page;
      link.append(number);
      link.dataset.page = item.page;
      link.addEventListener('click', () => goToPage(item.page));
      const edit = iconButton('edit', `编辑 ${item.title}`, () => editChapter(tab, index));
      edit.classList.add('outline-edit');
      row.append(edit);
    } else {
      link.disabled = !item.dest;
      if (item.dest) link.addEventListener('click', () => {
        void links.goToDestination(item.dest).catch(() => notify('无法跳转到这个章节。'));
      });
      if (depth < 32 && item.items?.length) entry.append(outlineList(tab, item.items, false, depth + 1));
    }
    list.append(entry);
  });
  return list;
}

function updateNavigationCurrent() {
  for (const element of currentNavigation) {
    if (Number(element.dataset.page) === active?.page) element.setAttribute('aria-current', 'page');
    else element.removeAttribute('aria-current');
  }
}

function renderNavigation() {
  navigationCleanup?.();
  navigationCleanup = null;
  currentNavigation = [];
  navContent.replaceChildren();
  const tab = active;
  const outlineMode = prefs.navigation === 'outline';
  const custom = ready && outlineMode && tab.outline && !tab.outline.length;
  $('mode-outline').setAttribute('aria-pressed', String(outlineMode));
  $('mode-pages').setAttribute('aria-pressed', String(!outlineMode));
  $('outline-tools').hidden = !custom;
  $('generate-outline').disabled = Boolean(tab?.outlineAbort);
  $('add-outline').disabled = Boolean(tab?.outlineAbort);
  $('generate-outline').textContent = tab?.outlineAbort ? '识别中…' : tab?.chapters.length ? '重新生成' : '生成目录';
  if (!prefs.sidebar) return;
  let message;
  if (!ready) message = '打开 PDF 后即可导航。';
  else if (!outlineMode) {
    const thumbnails = thumbnailList(tab.pdf, navContent, goToPage);
    navigationCleanup = thumbnails.dispose;
    currentNavigation = thumbnails.buttons;
    currentNavigation[tab.page - 1]?.scrollIntoView({ block: 'nearest' });
  } else if (!tab.outline) message = '正在读取目录…';
  else if (tab.outline.length) navContent.append(outlineList(tab, tab.outline, false));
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
  const slots = prefs.sidebar ? 14 : 7;
  const left = prefs.sidebar ? Math.min(prefs.leftWidth, width - slots - 300 - 240) : 0;
  const right = Math.min(prefs.rightWidth, width - slots - 300 - left);
  $('workspace').style.setProperty('--left-width', `${left}px`);
  $('workspace').style.setProperty('--right-width', `${right}px`);
  $('workspace').classList.toggle('navigation-hidden', !prefs.sidebar);
  $('navigation').hidden = !prefs.sidebar;
  $('left-divider').hidden = !prefs.sidebar;
  $('toggle-navigation').setAttribute('aria-pressed', String(prefs.sidebar));
  $('toggle-navigation').title = prefs.sidebar ? '隐藏导航栏' : '显示导航栏';
  for (const [id, minimum, maximum, value] of [['left-divider', 155, 380, left], ['right-divider', 240, 530, right]]) {
    $(id).setAttribute('aria-valuemin', minimum);
    $(id).setAttribute('aria-valuemax', maximum);
    $(id).setAttribute('aria-valuenow', Math.round(value));
  }
}

function resizeDivider(id, isLeft) {
  const element = $(id);
  const key = isLeft ? 'leftWidth' : 'rightWidth';
  const direction = isLeft ? 1 : -1;
  const min = isLeft ? 155 : 240;
  const maximum = isLeft ? 380 : 530;
  const current = () => Number(element.getAttribute('aria-valuenow'));
  function move(value) {
    const other = isLeft ? Number($('right-divider').getAttribute('aria-valuenow')) :
      prefs.sidebar ? Number($('left-divider').getAttribute('aria-valuenow')) : 0;
    const max = Math.min(maximum, $('workspace').clientWidth - 300 - (prefs.sidebar ? 14 : 7) - other);
    prefs[key] = Math.round(Math.min(Math.max(min, max), Math.max(min, value)));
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
let previousReadingWidth;
new ResizeObserver(([entry]) => {
  const width = entry.contentRect.width;
  if (ready && width && width !== previousReadingWidth && viewer.currentScaleValue === 'page-width') {
    setZoom('page-width');
  }
  previousReadingWidth = width;
}).observe(pdfContainer);
for (const mode of ['outline', 'pages']) $(`mode-${mode}`).addEventListener('click', () => {
  if (prefs.navigation === mode) return;
  prefs.navigation = mode;
  api.preferences(prefs);
  renderNavigation();
});
$('toggle-navigation').addEventListener('click', () => {
  prefs.sidebar = !prefs.sidebar;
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
  for (const file of recent) {
    const button = document.createElement('button');
    button.title = file.name;
    button.textContent = file.name;
    button.addEventListener('click', async () => {
      setRecent(false);
      const opened = await api.recent(file.id);
      if (opened) receive({ files: [opened], failed: 0 });
      else notify('找不到此文件。请从新位置重新打开。');
    });
    list.append(button);
  }
}
function setRecent(open) {
  $('recent-menu').hidden = !open;
  $('recent-toggle').setAttribute('aria-expanded', String(open));
  if (open) ($('recent-list').querySelector('button') ?? $('recent-toggle')).focus();
  else if ($('recent-menu').contains(document.activeElement)) $('recent-toggle').focus();
}
$('recent-toggle').addEventListener('click', () => setRecent($('recent-menu').hidden));
$('recent-clear').addEventListener('click', async () => { await api.clearRecent(); recent = []; renderRecent(); });
document.addEventListener('pointerdown', event => {
  if (!$('recent-menu').hidden && !$('recent-menu').contains(event.target) && !$('recent-toggle').contains(event.target)) setRecent(false);
});

const translationErrors = {
  tooLong: '选区太长，请少选一些文字。', blocked: '服务拒绝了请求，可以重试或切换服务。',
  rateLimit: '服务已达请求上限，请稍后重试。', invalidResponse: '服务没有返回可用的译文。',
  authentication: '服务未通过认证。请切换服务。', timeout: '翻译请求超时，请重试。',
  unavailable: '服务暂时不可用，可以重试或切换服务。', unsupportedLanguage: '服务不支持当前翻译方向。',
};
const translationKey = () => `${prefs.provider}/${prefs.direction}`;

function renderTranslation() {
  const tab = active;
  const text = tab?.text;
  const allowed = approved.includes(prefs.provider);
  const provider = providers[prefs.provider];
  $('consent').hidden = !provider || allowed || !text;
  if (provider && !allowed && text) $('consent-description').textContent =
    `启用 ${provider.name}后，划选的文字会发送到 ${new URL(provider.endpoint).hostname}。`;
  $('translation-empty').hidden = Boolean(text);
  $('excerpt').hidden = !text;
  $('excerpt-title').textContent = text ? `原文 · 第 ${tab.selectionPage} 页` : '原文';
  $('excerpt-text').textContent = text ?? '';
  const result = tab?.result?.key === translationKey() ? tab.result : null;
  $('result').hidden = !text || !allowed || !result;
  $('translation-result').textContent = result?.pending ? '正在翻译…' : result?.value ??
    (result?.error ? translationErrors[result.error] ?? translationErrors.unavailable : '');
  $('copy').hidden = !result?.value;
  $('retry-translation').hidden = !result?.error || result.error === 'tooLong';
}

async function translate(tab) {
  const key = translationKey();
  const request = ++tab.request;
  tab.result = null;
  if (!tab.text || !approved.includes(prefs.provider)) { if (tab === active) renderTranslation(); return; }
  tab.result = { key, pending: true };
  if (tab === active) renderTranslation();
  let result;
  try { result = await api.translate(prefs.provider, prefs.direction, tab.text); }
  catch { result = { error: 'unavailable' }; }
  if (request !== tab.request || byId.get(tab.id) !== tab) return;
  tab.result = { key, ...result };
  if (tab === active) renderTranslation();
}

function captureSelection() {
  if (!ready || !active) return;
  const selection = getSelection();
  if (!selection?.rangeCount || selection.isCollapsed) {
    if (active.text) {
      active.text = '';
      void translate(active);
    }
    return;
  }
  const from = selection.anchorNode?.parentElement?.closest('.page');
  const to = selection.focusNode?.parentElement?.closest('.page');
  if (!from || !to || !pdfContainer.contains(from) || !pdfContainer.contains(to)) return;
  const text = selection.toString().replace(/\u00ad/g, '').trim();
  if (!text) return;
  const tab = active;
  const page = Number(from.dataset.pageNumber);
  if (text === tab.text && page === tab.selectionPage) return;
  tab.text = text;
  tab.selectionPage = page;
  void translate(tab);
}
function queueSelection() {
  clearTimeout(selectionTimer);
  if (getSelection()?.isCollapsed) {
    captureSelection();
    return;
  }
  selectionTimer = setTimeout(captureSelection, 120);
}
pdfContainer.addEventListener('pointerup', event => { if (event.button === 0 && event.target.closest('.page')) queueSelection(); });
pdfContainer.addEventListener('keyup', event => {
  if (event.shiftKey || event.key.startsWith('Arrow')) queueSelection();
});
$('approve').addEventListener('click', async () => {
  const provider = prefs.provider;
  approved = await api.approve(provider);
  if (active?.text && prefs.provider === provider) void translate(active);
  else renderTranslation();
});
$('retry-translation').addEventListener('click', () => { if (active?.text) void translate(active); });
$('copy').addEventListener('click', async () => {
  const text = active?.result?.value;
  if (!text) return;
  try { await api.copy(text); notify('已复制译文。'); }
  catch { notify('请选中译文后按 Ctrl+C 复制。'); }
});
for (const id of ['provider', 'direction']) $(id).addEventListener('change', () => {
  prefs[id] = $(id).value;
  api.preferences(prefs);
  if (active?.text) void translate(active);
  else renderTranslation();
});

async function pickFiles() { receive(await api.open()); }
for (const id of ['open', 'home-open']) $(id).addEventListener('click', pickFiles);
$('sample').addEventListener('click', async () => receive(await api.sample()));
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
document.addEventListener('keydown', event => {
  if (document.querySelector('dialog[open]')) return;
  if (event.key === 'Escape') {
    if (!$('recent-menu').hidden) setRecent(false);
    else if (searchOpen) { hideSearch(); pdfContainer.focus(); }
    return;
  }
  if (!event.ctrlKey && !event.metaKey) return;
  const commands = { o: pickFiles, w: () => { if (active) closeTab(active); }, f: () => { if (ready) setSearch(true); },
    '+': () => stepZoom(1), '=': () => stepZoom(1), '-': () => stepZoom(-1), '0': () => setZoom('1'),
    tab: () => switchTab(event.shiftKey ? -1 : 1) };
  const command = commands[event.key.toLowerCase()];
  if (!command) return;
  event.preventDefault();
  void command();
});
window.addEventListener('beforeunload', () => { captureView(); api.flush(); });

async function boot() {
  api.onFiles(receive);
  const restored = await api.restore();
  approved = restored.approved;
  providers = restored.providers;
  recent = restored.recent;
  Object.assign(prefs, restored.preferences);
  for (const [id, provider] of Object.entries(providers)) $('provider').append(new Option(provider.name, id));
  $('provider').value = prefs.provider;
  $('direction').value = prefs.direction;
  layout();
  renderRecent();
  addFiles(restored.tabs);
  initialized = true;
  if (tabs.length) activate(byId.get(restored.active) ?? tabs[0]);
  else { updateDocument(); renderNavigation(); renderTranslation(); saveSession(); }
  if (restored.missing) notify(`${restored.missing} 个上次打开的文件无法访问。`);
  api.ready();
}
void boot().catch(() => notify('无法恢复阅读窗口。请重新启动应用。'));
