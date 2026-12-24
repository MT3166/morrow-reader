'use strict';
const { buildRequest, detectionRequest } = require('./translation-requests.cjs');
const { parseResponse, detectedLanguage } = require('./translation-responses.cjs');
const { providers, directions, core } = require('./providers.cjs');
const { setTimeout: delay } = require('node:timers/promises');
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
async function fetchText(request, fetcher, signal, stream, onProgress) {
  if (signal?.aborted) return { error: 'canceled' };
  const timeout = AbortSignal.timeout(stream ? 120000 : 40000);
  let partial;
  try {
    const { url, method, headers, body } = request;
    const response = await fetcher(url, {
      method,
      headers,
      body,
      redirect: 'error',
      signal: signal ? AbortSignal.any([signal, timeout]) : timeout,
    });
    const error = core.statusFailure(response.status);
    if (error || !response.body || Number(response.headers.get('content-length')) > maximumResponseSize) {
      await response.body?.cancel();
      if (stream && response.status === 504) return { error: 'gatewayTimeout' };
      if (stream && [502, 503].includes(response.status)) return { error: 'busy' };
      if (stream && response.status === 404) return { error: 'modelUnavailable' };
      return { error: error ?? 'invalidResponse' };
    }
    const chunks = [];
    const decoder = stream && new TextDecoder('utf-8', { fatal: true });
    let length = 0;
    for await (const chunk of response.body) {
      length += chunk.length;
      if (length > maximumResponseSize) return partial ? { error: 'interrupted', partial } : { error: 'invalidResponse' };
      if (!stream) { chunks.push(chunk); continue; }
      if (signal?.aborted) return { error: 'canceled' };
      const update = stream.push(decoder.decode(chunk, { stream: true }));
      if (update.error || update.value) return update;
      if (update.partial && update.partial !== partial) {
        partial = update.partial;
        onProgress?.(partial);
      }
    }
    if (stream) return stream.push(decoder.decode(), true);
    return { value: Buffer.concat(chunks).toString('utf8') };
  } catch (error) {
    if (signal?.aborted) return { error: 'canceled' };
    if (partial) return { error: 'interrupted', partial };
    if (timeout.aborted) return { error: 'timeout' };
    return { error: error?.name === 'TimeoutError' ? 'timeout' : 'unavailable' };
  }
}

async function translateBilibili(text, direction, settings, fetcher, signal, onProgress) {
  const queue = core.splitBilibili(text).value.map(part => ({ part, retry: true }));
  const completed = [];
  while (queue.length) {
    const { part, retry } = queue.shift();
    const request = buildRequest('bilibili', part, direction, settings);
    if (request.error) return request;
    const prefix = completed.length ? completed.join('\n') + '\n' : '';
    const result = await fetchText(request.value, fetcher, signal, core.bilibiliStream(),
      partial => onProgress?.(prefix + partial));
    if (signal?.aborted || result.error === 'canceled') return { error: 'canceled' };
    if (retry && result.error === 'gatewayTimeout' && part.length > 80) {
      const smaller = core.splitBilibili(part, Math.ceil(part.length / 2)).value;
      queue.unshift(...smaller.map(piece => ({ part: piece, retry: false })));
      continue;
    }
    if (retry && result.error === 'busy') {
      try { await delay(800, undefined, { signal }); } catch { return { error: 'canceled' }; }
      queue.unshift({ part, retry: false });
      continue;
    }
    if (result.error) {
      const partial = (prefix + (result.partial ?? '')).trim();
      return partial ? { error: result.error, partial } : result;
    }
    completed.push(result.value);
    if (queue.length) onProgress?.(completed.join('\n'));
  }
  return { value: completed.join('\n') };
}

async function translateSelection(
  providerId,
  directionId,
  text,
  settings = {},
  { context, fetcher = fetch, signal, onProgress } = {},
) {
  if (signal?.aborted) return { error: 'canceled' };
  if (!Object.hasOwn(directions, directionId)) return { error: 'unavailable' };
  if (!Object.hasOwn(providers, providerId)) return { error: 'unavailable' };
  if (typeof text !== 'string' || !text.trim()) return { error: 'invalidResponse' };
  if (text.length > providers[providerId].maximumLength) return { error: 'tooLong' };
  text = text.trim();
  if (providerId === 'bilibili') return translateBilibili(text, directionId, settings, fetcher, signal, onProgress);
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
