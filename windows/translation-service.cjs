'use strict';
const { buildRequest, detectionRequest } = require('./translation-requests.cjs');
const { parseResponse, detectedLanguage } = require('./translation-responses.cjs');
const { providers, directions, core } = require('./providers.cjs');
const maximumResponseSize = 2 * 1024 * 1024;
let toSimplified;

async function localLanguage(text) {
  if (/[\p{Script=Hiragana}\p{Script=Katakana}]/u.test(text)) return 'ja';
  if (/\p{Script=Hangul}/u.test(text)) return 'ko';
  if (/\p{Script=Han}/u.test(text)) {
    toSimplified ??= require('opencc-js/t2cn').Converter({ from: 't', to: 'cn' });
    return toSimplified(text) === text ? 'zh' : 'zh-Hant';
  }
  const { franc } = await import('franc-min');
  return {
    eng: 'en',
    deu: 'de',
    spa: 'es',
    fra: 'fr',
    ita: 'it',
    por: 'pt',
    rus: 'ru',
    tur: 'tr',
    vie: 'vi',
    jpn: 'ja',
    kor: 'ko',
    cmn: 'zh',
  }[franc(text)];
}
async function fetchText(request, fetcher, signal) {
  if (signal?.aborted) return { error: 'canceled' };
  try {
    const { url, method, headers, body } = request;
    const response = await fetcher(url, {
      method,
      headers,
      body,
      redirect: 'error',
      signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(40000)]) : AbortSignal.timeout(40000),
    });
    const error = core.statusFailure(response.status);
    if (error || !response.body || Number(response.headers.get('content-length')) > maximumResponseSize) {
      await response.body?.cancel();
      return { error: error ?? 'invalidResponse' };
    }
    const chunks = [];
    let length = 0;
    for await (const chunk of response.body) {
      length += chunk.length;
      if (length > maximumResponseSize) return { error: 'invalidResponse' };
      chunks.push(chunk);
    }
    return { value: Buffer.concat(chunks).toString('utf8') };
  } catch (error) {
    if (signal?.aborted) return { error: 'canceled' };
    return { error: error?.name === 'TimeoutError' ? 'timeout' : 'unavailable' };
  }
}
async function translateSelection(
  providerId,
  directionId,
  text,
  settings = {},
  { context, fetcher = fetch, signal } = {},
) {
  if (signal?.aborted) return { error: 'canceled' };
  if (!Object.hasOwn(directions, directionId)) return { error: 'unavailable' };
  if (!Object.hasOwn(providers, providerId)) return { error: 'unavailable' };
  if (typeof text !== 'string' || !text.trim()) return { error: 'invalidResponse' };
  if (text.length > providers[providerId].maximumLength) return { error: 'tooLong' };
  text = text.trim();
  const [initialSource, target] = directions[directionId];
  let source = initialSource || 'auto';
  // Validate length and settings before making an automatic detection request.
  let request = buildRequest(providerId, text, directionId, settings, { source });
  if (request.error && !(providerId === 'caiyun' && source === 'auto' && request.error === 'unsupportedLanguage'))
    return request;
  if (providerId === 'transmart' && source === 'auto') {
    const detection = detectionRequest(text, settings);
    if (detection.error) return detection;
    const response = await fetchText(detection.value, fetcher, signal);
    if (response.error) return response;
    const language = detectedLanguage(response.value);
    if (language.error) return language;
    source = language.value;
  } else if (providerId === 'caiyun') {
    if (source === 'auto') {
      try {
        source = await localLanguage([...text].length < 12 && typeof context === 'string' ? context : text);
      } catch {
        return { error: 'unsupportedLanguage' };
      }
    }
    if (!source) return { error: 'unsupportedLanguage' };
    if (source === target) return { value: text };
    const supported =
      target === 'en'
        ? ['zh', 'zh-Hant']
        : ['zh-Hant', 'en', 'ja', 'ko', 'de', 'es', 'fr', 'it', 'pt', 'ru', 'tr', 'vi'];
    if (!supported.includes(source)) return { error: 'unsupportedLanguage' };
  }
  request = buildRequest(providerId, text, directionId, settings, { source });
  if (request.error) return request;
  const response = await fetchText(request.value, fetcher, signal);
  if (response.error) return response;
  try {
    return parseResponse(providerId, response.value);
  } catch {
    return { error: 'invalidResponse' };
  }
}
module.exports = { translateSelection };
