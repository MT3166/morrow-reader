'use strict';
const { core } = require('./providers.cjs');
const authentication = new Set([
  '401',
  '403',
  'UNAUTHENTICATED',
  'PERMISSION_DENIED',
  'Auth-Failed',
  'UnauthorizedOperation',
  '52003',
  '54001',
  '58000',
  '90107',
  '101',
  '108',
  '110',
  '111',
  '112',
  '202',
  '203',
  '205',
  '206',
  '13003',
  '13004',
  '710012000',
  '710012001',
  '710022013',
]);
const rateLimit = new Set([
  '429',
  'RESOURCE_EXHAUSTED',
  '54003',
  '54004',
  '54005',
  '411',
  '412',
  '13002',
  '13005',
  'RequestLimitExceeded',
  '710012007',
  '676010003',
  '710022002',
  '710022004',
]);
function failure(code) {
  code = String(code ?? '');
  if (authentication.has(code) || code.startsWith('AuthFailure')) return { error: 'authentication' };
  if (rateLimit.has(code) || code.startsWith('LimitExceeded')) return { error: 'rateLimit' };
  return { error: 'invalidResponse' };
}
function nonEmpty(text) {
  return typeof text === 'string' && text.trim() ? { value: text.trim() } : { error: 'invalidResponse' };
}
function entities(text) {
  if (typeof text !== 'string') return text;
  for (const [entity, character] of [
    ['％3C', '<'],
    ['％3E', '>'],
    ['&lt;', '<'],
    ['&gt;', '>'],
    ['&quot;', '"'],
    ['&#39;', "'"],
    ['&#34;', '"'],
    ['&#38;', '&'],
    ['&#60;', '<'],
    ['&#62;', '>'],
    ['&#160;', ' '],
    ['&amp;', '&'],
  ]) {
    text = text.replace(new RegExp(entity, 'gi'), character);
  }
  return text;
}
function streamValue(object, doubao) {
  return doubao
    ? object?.data?.items?.find((item) => (item.index ?? 0) === 0)?.res
    : object?.successful === true
      ? object?.data?.transFull
      : undefined;
}
function stream(body, doubao) {
  try {
    const object = JSON.parse(body);
    if (object.code != null && String(object.code) !== '0') return failure(object.code);
    return nonEmpty(streamValue(object, doubao));
  } catch {}
  let translation;
  for (const event of body.replace(/\r\n/g, '\n').split('\n\n')) {
    const lines = event.split('\n');
    const name = lines
      .find((line) => line.startsWith('event:'))
      ?.slice(6)
      .trim();
    if (name === 'done') break;
    const data = lines.filter((line) => line.startsWith('data:')).map((line) => line.slice(5).trim());
    const payloads = doubao
      ? [data.join('\n')]
      : [...data, ...lines.map((line) => line.trim()).filter((line) => line.startsWith('{'))];
    for (const payload of payloads) {
      if (!payload || payload === '[DONE]') continue;
      let object;
      try {
        object = JSON.parse(payload);
      } catch {
        return { error: 'invalidResponse' };
      }
      if (object.code != null && String(object.code) !== '0') return failure(object.code);
      if (name === 'err' || (!doubao && object.successful !== true)) return { error: 'invalidResponse' };
      translation = streamValue(object, doubao) ?? translation;
    }
  }
  return nonEmpty(translation);
}
function detectedLanguage(body) {
  let object;
  try {
    object = JSON.parse(body);
  } catch {
    return { error: 'invalidResponse' };
  }
  if (object?.header?.ret_code != null && object.header.ret_code !== 'succ')
    return failure(object.header.ret_code);
  const language = object?.language;
  return typeof language === 'string' && language !== 'auto' && /^[A-Za-z][A-Za-z0-9-]{0,39}$/.test(language)
    ? { value: language }
    : { error: 'unsupportedLanguage' };
}
function parseResponseBody(provider, body) {
  if (Object.hasOwn(core.providers, provider)) return core.parse(provider, body);
  if (provider === 'youdaoAI' || ['doubao', 'doubaoVolc', 'doubaoMicrosoft'].includes(provider))
    return stream(body, provider !== 'youdaoAI');
  let json;
  try {
    json = JSON.parse(body.replace(/^\uFEFF/, ''));
  } catch {
    return { error: 'invalidResponse' };
  }
  if (json?.error && typeof json.error === 'object') return failure(json.error.code);
  let text;
  switch (provider) {
    case 'googleBrowser':
      text = entities(Array.isArray(json?.[0]?.[0]) ? json[0][0][0] : json?.[0]?.[0]);
      break;
    case 'azureTranslator':
      text = json?.[0]?.translations?.[0]?.text;
      break;
    case 'deepL':
      text = json?.translations?.[0]?.text;
      break;
    case 'deepLX':
      if (json?.code != null && String(json.code) !== '200') return failure(json.code);
      text = json?.data;
      break;
    case 'transmart':
      if (json?.header?.ret_code != null && json.header.ret_code !== 'succ') return failure(json.header.ret_code);
      text = json?.auto_translation?.[0];
      break;
    case 'caiyun':
      if (json?.rc != null && String(json.rc) !== '0') return failure(json.rc);
      text = json?.target?.[0];
      break;
    case 'googleCloud':
      text = entities(json?.data?.translations?.[0]?.translatedText);
      break;
    case 'niuTrans':
      if (json?.error_code != null && String(json.error_code) !== '0') return failure(json.error_code);
      text = json?.tgt_text;
      break;
    case 'baidu':
      if (json?.error_code != null && String(json.error_code) !== '52000') return failure(json.error_code);
      text = json?.trans_result
        ?.map((item) => item.dst)
        .filter((value) => typeof value === 'string')
        .join('\n');
      break;
    case 'tencent':
      if (json?.Response?.Error) return failure(json.Response.Error.Code);
      text = json?.Response?.TargetTextList?.[0];
      break;
    case 'youdao':
      if (json?.errorCode != null && String(json.errorCode) !== '0') return failure(json.errorCode);
      text = json?.translation?.join('\n');
      break;
    case 'openAIResponses':
      if (json?.status === 'incomplete') return { error: 'invalidResponse' };
      text = json?.output
        ?.filter((item) => item.type === 'message')
        .flatMap((item) => item.content ?? [])
        .filter((item) => item.type === 'output_text')
        .map((item) => item.text ?? '')
        .join('');
      break;
    case 'gemini':
      if (json?.candidates?.[0]?.finishReason === 'MAX_TOKENS') return { error: 'tooLong' };
      text = json?.candidates?.[0]?.content?.parts
        ?.filter((item) => item.thought !== true)
        .map((item) => item.text ?? '')
        .join('');
      break;
    case 'claude':
      if (json?.stop_reason === 'max_tokens') return { error: 'tooLong' };
      text = json?.content
        ?.filter((item) => item.type === 'text')
        .map((item) => item.text ?? '')
        .join('');
      break;
    default:
      if (json?.choices?.[0]?.finish_reason === 'length') return { error: 'tooLong' };
      text = json?.choices?.[0]?.message?.content;
  }
  return nonEmpty(text);
}
function parseResponse(provider, body) {
  try {
    return parseResponseBody(provider, body);
  } catch {
    return { error: 'invalidResponse' };
  }
}
module.exports = { parseResponse, detectedLanguage };
