'use strict';
const crypto = require('node:crypto');
const { providers, directions, core } = require('./providers.cjs');
const fail = (name) => {
  throw new Error(name);
};
function providerEndpoint(id, settings = {}) {
  const p = providers[id];
  if (!p) return fail('invalidResponse');
  const endpoint = (settings.endpoint || '').trim();
  if (!p.allowsEndpoint && endpoint && endpoint !== p.endpoint) return fail('invalidEndpoint');
  let url;
  try {
    url = new URL(endpoint || p.endpoint);
  } catch {
    return fail('invalidEndpoint');
  }
  if (
    !(
      url.protocol === 'https:' ||
      (url.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname))
    ) ||
    url.username ||
    url.password ||
    url.hash
  )
    return fail('invalidEndpoint');
  if (url.search) {
    const entries = [...url.searchParams];
    if (
      id !== 'azureOpenAI' ||
      entries.length !== 1 ||
      entries[0][0] !== 'api-version' ||
      !/^\d{4}-\d{2}-\d{2}(-preview)?$/.test(entries[0][1])
    )
      return fail('invalidEndpoint');
  }
  if (url.pathname.length > 1 && url.pathname.endsWith('/') && id !== 'deepLX')
    url.pathname = url.pathname.slice(0, -1);
  return url;
}
function validateSettings(id, rawSettings = {}) {
  try {
    const p = providers[id];
    if (!p) return fail('invalidResponse');
    const value = Object.fromEntries(
      ['endpoint', 'model', 'account', 'secret', 'region'].map((k) => [
        k,
        (k !== 'secret' || !p.signIn) && typeof rawSettings?.[k] === 'string' ? rawSettings[k].trim() : '',
      ]),
    );
    providerEndpoint(id, value);
    if (
      (p.requiresSecret && !value.secret) ||
      (p.requiresAccount && !value.account) ||
      (p.usesModel && !(value.model || p.model))
    )
      return fail('missingConfiguration');
    if (
      /[\x00-\x1f\x7f-\x9f]/u.test(value.secret) ||
      (p.usesRegion && value.region && !/^[A-Za-z0-9-]+$/.test(value.region)) ||
      (p.usesModel && !/^[A-Za-z0-9_./:@+-]+$/.test(value.model || p.model))
    )
      return fail('invalidCredentials');
    return { value };
  } catch (error) {
    return { error: error.message };
  }
}
const hash = (algorithm, text) => crypto.createHash(algorithm).update(text).digest('hex');
const hmac = (key, text) => crypto.createHmac('sha256', key).update(text).digest();
const encode = (value) =>
  encodeURIComponent(value.toWellFormed()).replace(
    /[!'()*]/g,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
const form = (pairs) => pairs.map(([k, v]) => `${k}=${encode(v)}`).join('&');
function buildRequest(id, text, directionId, rawSettings = {}, options = {}) {
  try {
    const p = providers[id],
      direction = directions[directionId];
    if (!p || !direction || typeof text !== 'string') return fail('invalidResponse');
    const validated = validateSettings(id, rawSettings);
    if (validated.error) return validated;
    const settings = validated.value;
    if (text.length > p.maximumLength) return fail('tooLong');
    const input = direction[0] || options.source || 'auto',
      target = direction[1];
    if (core.providers[id])
      return core.request(id, text, input, target, { model: settings.model, secret: settings.secret });
    const url = providerEndpoint(id, settings),
      type = p.interface,
      model = settings.model || p.model,
      secret = settings.secret,
      account = settings.account;
    const now = options.now === undefined ? new Date() : new Date(options.now),
      timestamp = String(Math.floor(now.getTime() / 1000)),
      salt = options.salt || crypto.randomUUID();
    const language = (value, source) => {
      if (value === 'zh')
        return (
          {
            googleBrowser: 'zh-CN',
            googleCloud: 'zh-CN',
            azureTranslator: 'zh-Hans',
            deepL: source ? 'ZH' : 'ZH-HANS',
            deepLX: 'ZH',
            youdao: 'zh-CHS',
            youdaoAI: 'zh-CHS',
          }[type] || value
        );
      return value === 'en' && ['deepL', 'deepLX'].includes(type) ? 'EN' : value;
    };
    const from = language(input, true),
      to = language(target, false);
    const headers = { 'Content-Type': 'application/json' };
    let body,
      method = 'POST';
    const append = (suffix) => {
      if (!url.pathname.endsWith(suffix)) url.pathname = (url.pathname === '/' ? '' : url.pathname) + suffix;
    };
    const authorize = () => {
      if (secret) headers.Authorization = `Bearer ${secret}`;
    };
    const json = (value) => JSON.stringify(value);
    switch (type) {
      case 'googleBrowser':
        headers['Content-Type'] = 'application/json+protobuf';
        headers['X-Goog-Api-Key'] = secret;
        body = json([[[text], from, to], 'te_lib']);
        break;
      case 'doubaoWeb': {
        const device =
          String(crypto.randomInt(100000000, 1000000000)) + String(crypto.randomInt(100000000, 1000000000));
        for (const [k, v] of [
          ['language', 'zh'],
          ['browser_language', 'zh-CN'],
          ['device_platform', 'web'],
          ['aid', '586864'],
          ['real_aid', '586864'],
          ['pkg_type', 'release_version'],
          ['device_id', '0'],
          ['tea_uuid', device],
          ['web_id', device],
          ['is_new_user', '0'],
          ['region', ''],
          ['sys_region', ''],
          ['use-olympus-account', '1'],
          ['samantha_web', '1'],
          ['version', '1.38.0'],
          ['version_code', '20800'],
          ['pc_version', '1.38.0'],
          ['web_tab_id', crypto.randomUUID()],
        ])
          url.searchParams.append(k, v);
        headers.Accept = 'text/event-stream';
        body = json({
          raw_text: [text],
          target_lang: to,
          translate_service: id === 'doubaoVolc' ? '0' : id === 'doubaoMicrosoft' ? '3' : '1',
        });
        break;
      }
      case 'deepL':
        append('/translate');
        headers.Authorization = `DeepL-Auth-Key ${secret}`;
        headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
        body = form([['text', text], ...(from === 'auto' ? [] : [['source_lang', from]]), ['target_lang', to]]);
        break;
      case 'deepLX':
        authorize();
        body = json({ text, source_lang: from, target_lang: to });
        break;
      case 'transmart':
        authorize();
        body = json({
          header: { fn: 'auto_translation', client_key: account },
          type: 'plain',
          model_category: 'normal',
          source: { lang: from, text_list: [text] },
          target: { lang: to },
        });
        break;
      case 'caiyun':
        append('/translator');
        headers['X-Authorization'] = `token ${secret}`;
        body = json({ source: [text], trans_type: `${from}2${to}` });
        break;
      case 'googleCloud':
        headers['X-Goog-Api-Key'] = secret;
        body = json({ q: [text], target: to, format: 'text', ...(from === 'auto' ? {} : { source: from }) });
        break;
      case 'niuTrans':
        if (Buffer.byteLength(text) > 5000) return fail('tooLong');
        body = json({ src_text: text, from, to, apikey: secret });
        break;
      case 'baidu':
        if (Buffer.byteLength(text) > 6000) return fail('tooLong');
        url.search = form([
          ['from', from],
          ['to', to],
          ['q', text],
          ['salt', salt],
          ['appid', account],
          ['sign', hash('md5', account + text + salt + secret)],
        ]);
        method = 'GET';
        break;
      case 'tencent': {
        if (url.pathname !== '/') return fail('invalidEndpoint');
        body = json({ ProjectId: 0, Source: from, SourceTextList: [text], Target: to });
        const day = now.toISOString().slice(0, 10),
          scope = `${day}/tmt/tc3_request`,
          contentType = 'application/json; charset=utf-8';
        const canonical = `POST\n/\n\ncontent-type:${contentType}\nhost:${url.host}\n\ncontent-type;host\n${hash('sha256', body)}`;
        const signed = `TC3-HMAC-SHA256\n${timestamp}\n${scope}\n${hash('sha256', canonical)}`;
        const key = hmac(hmac(hmac('TC3' + secret, day), 'tmt'), 'tc3_request');
        Object.assign(headers, {
          'Content-Type': contentType,
          'X-TC-Action': 'TextTranslateBatch',
          'X-TC-Version': '2018-03-21',
          'X-TC-Timestamp': timestamp,
          'X-TC-Region': settings.region || 'ap-beijing',
          Authorization: `TC3-HMAC-SHA256 Credential=${account}/${scope}, SignedHeaders=content-type;host, Signature=${hmac(key, signed).toString('hex')}`,
        });
        break;
      }
      case 'youdao':
      case 'youdaoAI': {
        const sample = text.length > 20 ? text.slice(0, 10) + text.length + text.slice(-10) : text;
        const fields = [
          [type === 'youdaoAI' ? 'i' : 'q', text],
          ['from', from],
          ['to', to],
          ['appKey', account],
          ['salt', salt],
          ['curtime', timestamp],
          ['signType', 'v3'],
          ['sign', hash('sha256', account + sample + salt + timestamp + secret)],
        ];
        if (type === 'youdaoAI') {
          fields.push(['streamType', 'full'], ['handleOption', '0']);
          headers.Accept = 'text/event-stream';
        }
        headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
        body = form(fields);
        break;
      }
      case 'azureTranslator':
        append('/translate');
        url.searchParams.append('api-version', '3.0');
        url.searchParams.append('to', to);
        if (from !== 'auto') url.searchParams.append('from', from);
        headers['Ocp-Apim-Subscription-Key'] = secret;
        headers['Ocp-Apim-Subscription-Region'] = settings.region || 'eastasia';
        body = json([{ text }]);
        break;
      default: {
        const names = { zh: '简体中文', en: '英语' },
          prompt = `请将以下${names[direction[0]] || ''}文本翻译为${names[target]}，保留术语和原有格式，仅输出译文。\n\n${text}`,
          messages = [{ role: 'user', content: prompt }];
        if (type === 'responses') {
          append('/responses');
          authorize();
          body = json({ model, input: prompt });
        } else if (type === 'gemini') {
          append('/v1beta');
          url.pathname += `/models/${model.replace(/^models\//, '')}:generateContent`;
          headers['X-Goog-Api-Key'] = secret;
          body = json({ contents: [{ role: 'user', parts: [{ text: prompt }] }] });
        } else if (type === 'anthropic') {
          append('/v1');
          append('/messages');
          headers['x-api-key'] = secret;
          headers['anthropic-version'] = '2023-06-01';
          body = json({ model, messages, max_tokens: 4096, stream: false });
        } else if (type === 'azureChat') {
          headers['api-key'] = secret;
          if (url.pathname.endsWith('/openai/v1')) {
            if (url.search) return fail('invalidEndpoint');
            append('/chat/completions');
            body = json({ model, messages, stream: false });
          } else {
            if ((url.pathname !== '/' && !url.pathname.endsWith('/openai')) || model.includes('/'))
              return fail('invalidEndpoint');
            append('/openai');
            url.pathname += `/deployments/${model}/chat/completions`;
            if (!url.search) url.searchParams.append('api-version', '2024-10-21');
            body = json({ messages, stream: false });
          }
        } else {
          append('/chat/completions');
          authorize();
          body =
            type === 'qwenMT'
              ? json({
                  model,
                  stream: false,
                  messages: [{ role: 'user', content: text }],
                  translation_options: {
                    source_lang: direction[0] ? { zh: 'Chinese', en: 'English' }[direction[0]] : 'auto',
                    target_lang: { zh: 'Chinese', en: 'English' }[target],
                  },
                })
              : json({ model, messages, stream: false });
        }
      }
    }
    return { value: { url: url.toString(), method, headers, body } };
  } catch (error) {
    return { error: error.message };
  }
}
function detectionRequest(text, settings) {
  const result = buildRequest('transmart', text, 'automaticToChinese', settings);
  if (result.value)
    result.value.body = JSON.stringify({
      header: { fn: 'text_analysis', client_key: settings.account },
      type: 'plain',
      text,
      normalize: { merge_broken_line: false },
    });
  return result;
}
module.exports = { validateSettings, providerEndpoint, buildRequest, detectionRequest };
