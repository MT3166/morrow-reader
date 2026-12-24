'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { parseResponse, detectedLanguage } = require('../translation-responses.cjs');
const { translateSelection } = require('../translation-service.cjs');

const event = content => 'data: ' + JSON.stringify({ choices: [{ delta: { content } }] }) + '\r\n\r\n';
const done = 'data: [DONE]\n\n';
const bilibili = (fetcher, onProgress, text = 'Hello') =>
  translateSelection('bilibili', 'automaticToChinese', text, {}, { fetcher, onProgress });

test('Index-Translate streams fragmented UTF-8, hides thinking and accepts ordinary JSON', async () => {
  const updates = [];
  const data = Buffer.from(': ping\n\n' + event('<thi') + event('nk>hidden</think>你') + event('好') + done);
  const result = await bilibili(async () => new Response(new ReadableStream({ start(controller) {
    for (const byte of data) controller.enqueue(Uint8Array.of(byte));
    controller.close();
  } })), text => updates.push(text));
  assert.deepEqual(result, { value: '你好' });
  assert.equal(updates[0], '你');
  assert.ok(updates.every(value => '你好'.startsWith(value)));
  const json = { choices: [{ message: { content: '<think>hidden</think>译文' } }] };
  assert.deepEqual(await bilibili(async () => Response.json(json)), { value: '译文' });
});

test('Index-Translate keeps partial output on interruption and never retries rate limits', async () => {
  assert.deepEqual(await bilibili(async () => new Response(event('部分'))), { error: 'interrupted', partial: '部分' });
  let count = 0;
  assert.deepEqual(await bilibili(async () => { count++; return new Response('', { status: 429 }); }), { error: 'rateLimit' });
  assert.equal(count, 1);
  assert.deepEqual(await bilibili(async () => new Response('data: {"choices":[{"finish_reason":"length"}]}\n\n' + done)), { error: 'tooLong' });
});

test('Index-Translate splits long input and halves a timed out piece only once', async () => {
  const inputs = [];
  const text = 'A sentence. '.repeat(100).trim();
  const result = await bilibili(async (_, options) => {
    inputs.push(JSON.parse(options.body).messages[0].content.split('\n\n').at(-1));
    if (inputs.length === 1) return new Response('', { status: 504 });
    return new Response(event('译') + done);
  }, undefined, text);
  assert.ok(inputs[0].length <= 800 && inputs[1].length < inputs[0].length);
  assert.equal(inputs.slice(1).join(' ').replace(/\s+/g, ' '), text);
  assert.equal(result.value.replace(/\s/g, ''), '译'.repeat(inputs.length - 1));
});

test('Index-Translate retries busy services once, respects cancellation and reports unavailable models', async () => {
  let count = 0;
  const busy = async () => new Response('', { status: ++count === 1 ? 502 : 503 });
  assert.deepEqual(await bilibili(busy), { error: 'busy' });
  assert.equal(count, 2);
  const controller = new AbortController();
  const result = translateSelection('bilibili', 'automaticToChinese', 'sample', {}, {
    fetcher: busy, signal: controller.signal, onProgress: () => assert.fail('unexpected progress'),
  });
  controller.abort();
  assert.deepEqual(await result, { error: 'canceled' });
  assert.equal(count, 3);
  assert.deepEqual(await bilibili(async () => Response.json({ error: { code: 'model_not_found' } })), { error: 'modelUnavailable' });
});

test('aborts an active translation and sends no request when already canceled', async () => {
  const controller = new AbortController();
  let calls = 0;
  const fetcher = async (_url, { signal }) => {
    calls++;
    return new Promise((resolve, reject) => signal.addEventListener('abort', () => reject(signal.reason), { once: true }));
  };
  const request = translateSelection('google', 'automaticToChinese', 'sample', {}, { fetcher, signal: controller.signal });
  controller.abort();
  assert.deepEqual(await Promise.race([request, new Promise(resolve => setTimeout(resolve, 50))]), { error: 'canceled' });
  assert.deepEqual(await translateSelection('google', 'automaticToChinese', 'sample', {}, { fetcher, signal: controller.signal }), { error: 'canceled' });
  assert.equal(calls, 1);
});

test('parses provider response envelopes', () => {
  const fixtures = {
    googleBrowser: [[['A &amp; B']]],
    deepL: { translations: [{ text: '译文' }] },
    deepLX: { code: 200, data: '译文' },
    transmart: { header: { ret_code: 'succ' }, auto_translation: ['译文'] },
    caiyun: { rc: 0, target: ['译文'] },
    googleCloud: { data: { translations: [{ translatedText: '译文' }] } },
    niuTrans: { tgt_text: '译文' },
    baidu: { trans_result: [{ dst: '译' }, { dst: '文' }] },
    tencent: { Response: { TargetTextList: ['译文'] } },
    youdao: { errorCode: '0', translation: ['译文'] },
    openAIResponses: { output: [{ type: 'message', content: [{ type: 'output_text', text: '译文' }] }] },
    gemini: { candidates: [{ content: { parts: [{ text: 'hidden', thought: true }, { text: '译文' }] } }] },
    claude: { content: [{ type: 'text', text: '译文' }] },
    azureTranslator: [{ translations: [{ text: '译文' }] }],
    deepSeek: { choices: [{ message: { content: '译文' } }] },
  };
  for (const [provider, fixture] of Object.entries(fixtures)) {
    const expected = provider === 'googleBrowser' ? 'A & B' : provider === 'baidu' ? '译\n文' : '译文';
    assert.deepEqual(parseResponse(provider, JSON.stringify(fixture)), { value: expected }, provider);
  }
});

test('handles stream updates, errors and incomplete output', () => {
  assert.deepEqual(
    parseResponse(
      'doubao',
      'event: message\ndata: {"data":{"items":[{"index":0,"res":"译文"}]}}\n\nevent: done\n\n',
    ),
    { value: '译文' },
  );
  assert.deepEqual(parseResponse('youdaoAI', 'data: {"successful":true,"data":{"transFull":"译文"}}\n\n'), {
    value: '译文',
  });
  assert.deepEqual(parseResponse('deepLX', '{"code":429}'), { error: 'rateLimit' });
  assert.deepEqual(parseResponse('gemini', '{"candidates":[{"finishReason":"MAX_TOKENS"}]}'), {
    error: 'tooLong',
  });
  assert.deepEqual(detectedLanguage('{"language":"en"}'), { value: 'en' });
  assert.deepEqual(detectedLanguage('{"language":"auto"}'), { error: 'unsupportedLanguage' });
});

test('bounds requests and maps transport status with synthetic fetch', async () => {
  let calls = 0;
  const fetcher = async (_url, options) => {
    calls++;
    assert.equal(options.redirect, 'error');
    return new Response(JSON.stringify([['译文']]), { status: 200 });
  };
  assert.deepEqual(await translateSelection('google', 'automaticToChinese', 'hello', {}, { fetcher }), {
    value: '译文',
  });
  assert.deepEqual(await translateSelection('google', 'automaticToChinese', 'a'.repeat(1801), {}, { fetcher }), {
    error: 'tooLong',
  });
  assert.equal(calls, 1);
  assert.deepEqual(
    await translateSelection(
      'google',
      'automaticToChinese',
      'hello',
      {},
      { fetcher: async () => new Response('', { status: 429 }) },
    ),
    { error: 'rateLimit' },
  );
});

test('detects source locally and sends only the selection to Caiyun', async () => {
  const cases = [
    ['猫', 'これは日本語の文章です。猫がいます。', 'ja2zh'],
    ['책', '이것은 한국어 문장입니다. 책을 읽습니다.', 'ko2zh'],
    ['閱讀', '這是一篇關於圖書館和閱讀習慣的繁體中文文章。', 'zh-Hant2zh'],
    ['hello', 'This is a longer English sentence about reading books in the library.', 'en2zh'],
  ];
  for (const [selection, context, direction] of cases) {
    const result = await translateSelection(
      'caiyun',
      'automaticToChinese',
      selection,
      { secret: 'test' },
      {
        context,
        fetcher: async (_url, options) => {
          const body = JSON.parse(options.body);
          assert.deepEqual(body.source, [selection]);
          assert.equal(body.trans_type, direction);
          assert.ok(!options.body.includes(context));
          return new Response('{"rc":0,"target":["译文"]}');
        },
      },
    );
    assert.deepEqual(result, { value: '译文' });
  }
  assert.deepEqual(await translateSelection('caiyun', 'automaticToChinese', '中文句子', { secret: 'test' }), {
    value: '中文句子',
  });
});

test('performs Transmart detection before translating and maps transport failures', async () => {
  const bodies = [];
  const fetcher = async (_url, options) => {
    const body = JSON.parse(options.body);
    bodies.push(body);
    return new Response(JSON.stringify(bodies.length === 1 ? { language: 'en' } : { auto_translation: ['译文'] }));
  };
  const settings = { endpoint: 'https://example.com', account: 'test' };
  assert.deepEqual(await translateSelection('transmart', 'automaticToChinese', 'hello', settings, { fetcher }), {
    value: '译文',
  });
  assert.equal(bodies[0].header.fn, 'text_analysis');
  assert.equal(bodies[1].source.lang, 'en');
  const huge = new Response('x'.repeat(2 * 1024 * 1024 + 1));
  assert.deepEqual(
    await translateSelection('google', 'automaticToChinese', 'hello', {}, { fetcher: async () => huge }),
    { error: 'invalidResponse' },
  );
});

test('maps common local languages and transport errors', async () => {
  const samples = [
    ['de', 'Dies ist ein deutscher Satz über Bücher und das Lesen in einer großen Bibliothek.'],
    ['es', 'Esta es una frase en español sobre los libros y la lectura en una biblioteca.'],
    ['fr', 'Cette phrase française parle des livres et de la lecture dans une bibliothèque.'],
    ['it', 'Questa frase italiana parla dei libri e della lettura in una biblioteca.'],
    ['pt', 'Esta frase em português fala sobre livros e leitura em uma biblioteca.'],
    ['ru', 'Это русское предложение о книгах и чтении в большой библиотеке.'],
    ['tr', 'Bu Türkçe cümle kitaplar ve bir kütüphanede okumak hakkında yazılmıştır.'],
    ['vi', 'Đây là một câu tiếng Việt nói về sách và việc đọc trong thư viện.'],
  ];
  for (const [language, context] of samples) {
    let sent;
    const result = await translateSelection(
      'caiyun',
      'automaticToChinese',
      'word',
      { secret: 'test' },
      {
        context,
        fetcher: async (_url, options) => {
          sent = JSON.parse(options.body).trans_type;
          return new Response('{"target":["译文"]}');
        },
      },
    );
    assert.deepEqual(result, { value: '译文' }, language);
    assert.equal(sent, `${language}2zh`, language);
  }
  const timeout = Object.assign(new Error('timed out'), { name: 'TimeoutError' });
  assert.deepEqual(
    await translateSelection(
      'google',
      'automaticToChinese',
      'hi',
      {},
      {
        fetcher: async () => {
          throw timeout;
        },
      },
    ),
    { error: 'timeout' },
  );
});
