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
      const prompt = `请将以下${Object.hasOwn(names, source) ? names[source] : ''}文本翻译为${names[target]}，保留术语和原有格式，仅输出译文。\n\n${text}`;
      body = JSON.stringify({ model: model || details.model, messages: [{ role: 'user', content: prompt }], stream: false,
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

  function parse(provider, body) {
    let json;
    try { json = JSON.parse(body.replace(/^\uFEFF/, '')); } catch { return { error: 'invalidResponse' }; }
    if (json?.error && typeof json.error === 'object') return { error: responseFailure(json.error.code) };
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
      text = choice?.message?.content;
    }
    if (typeof text !== 'string' || !text.trim()) return { error: 'invalidResponse' };
    return { value: text.trim() };
  }

  return { providers, request, parse, statusFailure };
})();

if (typeof module !== 'undefined') module.exports = translationCore;
