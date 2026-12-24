/* Shared by JavaScriptCore on macOS and the Electron main process. */
'use strict';

const translationCore = (() => {
  const providers = {
    google: { name: 'Google 翻译', endpoint: 'https://translate.googleapis.com/translate_a/t', model: '', maximumLength: 1800 },
    bing: { name: 'Bing（微软翻译）', endpoint: 'https://edge.microsoft.com/translate/translatetext', model: '', maximumLength: 1800 },
    bilibili: { name: '哔哩哔哩翻译', endpoint: 'https://index-translate.bilibili.com/v1', model: 'Index-Translate-35B-A3B', maximumLength: 4000 },
  };
  const names = { zh: '简体中文', en: '英语' };
  const entities = [
    ['％3C', '<'], ['％3E', '>'], ['&lt;', '<'], ['&gt;', '>'], ['&quot;', '"'], ['&#39;', "'"],
    ['&#34;', '"'], ['&#38;', '&'], ['&#60;', '<'], ['&#62;', '>'], ['&#160;', ' '], ['&amp;', '&'],
  ];
  const authentication = new Set(['401', '403', 'UNAUTHENTICATED', 'PERMISSION_DENIED', 'Auth-Failed', 'UnauthorizedOperation',
    '52003', '54001', '58000', '90107', '101', '108', '110', '111', '112', '202', '203', '205', '206', '13003', '13004',
    '710012000', '710012001', '710022013']);
  const rateLimit = new Set(['429', 'RESOURCE_EXHAUSTED', '54003', '54004', '54005', '411', '412', '13002', '13005',
    'RequestLimitExceeded', '710012007', '676010003', '710022002', '710022004']);

  function formValue(text) {
    return encodeURIComponent(text.toWellFormed()).replace(/[!'()*]/g, character =>
      `%${character.charCodeAt(0).toString(16).toUpperCase()}`);
  }

  function request(provider, text, source, target, { model, secret } = {}) {
    if (!Object.hasOwn(providers, provider) || typeof text !== 'string') return { error: 'invalidResponse' };
    const details = providers[provider];
    if (text.length > details.maximumLength) return { error: 'tooLong' };
    if (!Object.hasOwn(names, target)) return { error: 'unsupportedLanguage' };
    let url = details.endpoint;
    const headers = { 'Content-Type': 'application/json' };
    let body;

    if (provider === 'google') {
      const code = language => language === 'zh' ? 'zh-CN' : formValue(language);
      url += `?client=gtx&dt=t&sl=${code(source)}&tl=${code(target)}`;
      headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
      body = `q=${formValue(text)}`;
    } else if (provider === 'bing') {
      const code = language => language === 'zh' ? 'zh-Hans' : formValue(language);
      url += `?to=${code(target)}&isEnterpriseClient=false`;
      if (source !== 'auto') url += `&from=${code(source)}`;
      body = JSON.stringify([text]);
    } else {
      url += '/chat/completions';
      headers['User-Agent'] = 'Index-Translate-Client/1.0';
      if (secret) headers.Authorization = `Bearer ${secret}`;
      const prompt = `请将以下${Object.hasOwn(names, source) ? names[source] : ''}文本翻译为${names[target]}，直接输出翻译结果，不要进行任何解释。\n\n${text}`;
      body = JSON.stringify({ model: model || details.model, messages: [{ role: 'user', content: prompt }], stream: true,
        temperature: 0, max_tokens: 4096, chat_template_kwargs: { enable_thinking: false } });
    }
    return { value: { url, method: 'POST', headers, body } };
  }

  function responseFailure(code) {
    code = String(code ?? '');
    if (authentication.has(code) || code.startsWith('AuthFailure')) return 'authentication';
    if (rateLimit.has(code) || code.startsWith('LimitExceeded')) return 'rateLimit';
    return 'invalidResponse';
  }

  function statusFailure(status) {
    if (status >= 200 && status < 300) return null;
    if (status === 401 || status === 403) return 'authentication';
    if (status === 412) return 'blocked';
    if (status === 413) return 'tooLong';
    if (status === 429 || status === 456) return 'rateLimit';
    return 'unavailable';
  }

  function splitBilibili(text, limit = 800) {
    if (!Number.isSafeInteger(limit) || limit < 2) return { error: 'tooLong' };
    const parts = [];
    while (text.length > limit) {
      let end = limit;
      const portion = text.slice(0, limit);
      for (const boundary of [/[。！？!?\n]|\.(?=\s)/gu, /[，,；;\s]/gu]) {
        const last = [...portion.matchAll(boundary)].at(-1);
        if (last && last.index >= limit / 2) { end = last.index + 1; break; }
      }
      if (/[\uD800-\uDBFF]/u.test(text[end - 1])) end--;
      parts.push(text.slice(0, end).trim());
      text = text.slice(end).trimStart();
    }
    parts.push(text.trim());
    return { value: parts.filter(Boolean) };
  }

  function bilibiliFailure(error) {
    if (error.code === 'model_not_found' || /model.*(?:not found|does not exist|not available)/i.test(error.message)) {
      return 'modelUnavailable';
    }
    return responseFailure(error.code);
  }

  function cleanTranslation(text, streaming = false) {
    if (typeof text !== 'string') return '';
    const visible = text.replace(/<think>[\s\S]*?<\/think>/gi, '').split('</think>').at(-1).split('<think>')[0].trim();
    const tag = visible.lastIndexOf('<');
    if (streaming && tag >= 0 && '<think>'.startsWith(visible.slice(tag))) return visible.slice(0, tag).trim();
    return visible;
  }

  function bilibiliStream() {
    let buffer = '', content = '', error, done = false, stopped = false;
    function readEvent(record) {
      const payload = record.split(/\r?\n/).filter(line => line.startsWith('data:'))
        .map(line => line.slice(5).trimStart()).join('\n').trim();
      if (!payload || done || error) return;
      if (payload === '[DONE]') { done = true; return; }
      let json;
      try { json = JSON.parse(payload); } catch { error = 'interrupted'; return; }
      if (json?.error) { error = bilibiliFailure(json.error); return; }
      const choice = json?.choices?.[0];
      if (!choice) return;
      const delta = choice.delta?.content;
      if (typeof delta === 'string') content += delta;
      if (choice.finish_reason === 'stop') stopped = true;
      else if (choice.finish_reason) error = choice.finish_reason === 'length' ? 'tooLong' : 'invalidResponse';
    }
    function push(chunk, final = false) {
      buffer += chunk;
      buffer = buffer.replace(/^\uFEFF/, '');
      if (buffer.trimStart().startsWith('{')) return final ? parse('bilibili', buffer) : {};
      const records = buffer.split(/\r?\n\r?\n/);
      buffer = final ? '' : records.pop();
      for (const record of records) readEvent(record);
      const partial = cleanTranslation(content, !done && !stopped);
      if (final && !done && !stopped && !error) error = content ? 'interrupted' : 'invalidResponse';
      if (error) return partial ? { error, partial } : { error };
      if (final || done) return partial ? { value: partial } : { error: 'invalidResponse' };
      return partial ? { partial } : {};
    }
    return { push };
  }

  function parse(provider, body) {
    if (provider === 'bilibili' && /^\s*(?:data:|event:|:)/.test(body)) return bilibiliStream().push(body, true);
    let json;
    try { json = JSON.parse(body.replace(/^\uFEFF/, '')); } catch { return { error: 'invalidResponse' }; }
    if (json?.error && typeof json.error === 'object') {
      return { error: provider === 'bilibili' ? bilibiliFailure(json.error) : responseFailure(json.error.code) };
    }
    let text;
    if (provider === 'google' && Array.isArray(json)) {
      text = Array.isArray(json[0]) ? json[0][0] : json[0];
      if (typeof text === 'string') {
        for (const [entity, character] of entities) text = text.replace(new RegExp(entity, 'gi'), character);
      }
    } else if (provider === 'bing' && Array.isArray(json)) {
      text = json[0]?.translations?.[0]?.text;
    } else if (provider === 'bilibili') {
      const choice = json?.choices?.[0];
      if (choice?.finish_reason === 'length') return { error: 'tooLong' };
      if (choice?.finish_reason && choice.finish_reason !== 'stop') return { error: 'invalidResponse' };
      text = cleanTranslation(choice?.message?.content);
    }
    if (typeof text !== 'string' || !text.trim()) return { error: 'invalidResponse' };
    return { value: text.trim() };
  }

  return { providers, request, parse, statusFailure, bilibiliStream, splitBilibili };
})();

if (typeof module !== 'undefined') module.exports = translationCore;
