'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { providers, directions, core } = require('../providers.cjs');
const {
  buildRequest,
  validateSettings,
  providerEndpoint,
  detectionRequest,
} = require('../translation-requests.cjs');

test('catalog covers all Swift providers and directions', () => {
  assert.equal(Object.keys(providers).length, 36);
  assert.deepEqual(directions.automaticToChinese, [null, 'zh']);
  assert.equal(core.providers.google.name, providers.google.name);
});
test('Google shared request matches Swift fixture', () => {
  const { value } = buildRequest('google', 'A + B & C?', 'automaticToChinese', {});
  assert.equal(value.url, 'https://translate.googleapis.com/translate_a/t?client=gtx&dt=t&sl=auto&tl=zh-CN');
  assert.equal(value.body, 'q=A%20%2B%20B%20%26%20C%3F');
});
test('Doubao variants use the logged-in transport without a manual cookie field', () => {
  for (const [id, mode] of [['doubao', '1'], ['doubaoVolc', '0'], ['doubaoMicrosoft', '3']]) {
    assert.equal(providers[id].signIn, true);
    assert.equal(providers[id].requiresSecret, false);
    assert.ok(validateSettings(id).value);
    const { value } = buildRequest(id, 'Hello', 'englishToChinese', { secret: 'legacy-fixture' });
    assert.equal(Object.keys(value.headers).some(name => name.toLowerCase() === 'cookie'), false);
    assert.equal(JSON.parse(value.body).translate_service, mode);
  }
});
test('each provider builds a request with synthetic settings', () => {
  for (const [id, provider] of Object.entries(providers)) {
    const settings = {
      secret: 'secret',
      account: 'account',
      model: provider.model || 'test-model',
      endpoint: provider.endpoint || 'https://example.test',
    };
    assert.ok(
      buildRequest(id, 'Hello', 'englishToChinese', settings, {
        now: new Date('2024-01-02T03:04:05Z'),
        salt: 'salt',
      }).value,
      id,
    );
  }
});
test('validation rejects invalid endpoint and missing credentials', () => {
  assert.equal(validateSettings('deepSeek', {}).error, 'missingConfiguration');
  assert.equal(validateSettings('google', { endpoint: 'https://example.test' }).error, 'invalidEndpoint');
  assert.throws(() => providerEndpoint('deepLX', { endpoint: 'http://example.test' }));
});
test('detection request has text analysis payload', () => {
  const result = detectionRequest('Hello', { endpoint: 'https://example.test', account: 'key' });
  assert.equal(JSON.parse(result.value.body).header.fn, 'text_analysis');
});

test('all Swift direction fixtures send Chinese source and English target', () => {
  const expected = {
    googleWeb: 'sl=zh-CN&tl=en',
    edge: 'to=en',
    azureTranslator: 'to=en',
    googleBrowser: '"zh-CN","en"',
    doubaoWeb: '"target_lang":"en"',
    deepL: 'source_lang=ZH&target_lang=EN',
    deepLX: '"target_lang":"EN"',
    transmart: '"target":{"lang":"en"}',
    caiyun: '"trans_type":"zh2en"',
    googleCloud: '"target":"en"',
    niuTrans: '"to":"en"',
    baidu: 'to=en',
    youdao: 'to=en',
    youdaoAI: 'to=en',
    tencent: '"Target":"en"',
    qwenMT: '"source_lang":"Chinese","target_lang":"English"',
  };
  for (const [id, p] of Object.entries(providers)) {
    const settings = {
      endpoint: p.endpoint || 'https://fixture.example',
      model: 'fixture-model',
      account: 'app',
      secret: 'key',
    };
    const { value } = buildRequest(id, '白纸', 'chineseToEnglish', settings);
    assert.ok(
      (value.url + (value.body || '')).includes(expected[p.interface] || '请将以下简体中文文本翻译为英语'),
      id,
    );
  }
});
test('signed services produce deterministic signatures', () => {
  const options = { now: new Date('2024-01-02T03:04:05Z'), salt: 'salt' };
  const settings = { account: 'app', secret: 'key' };
  const baidu = buildRequest('baidu', 'hello', 'automaticToChinese', settings, options).value;
  assert.equal(
    new URL(baidu.url).searchParams.get('sign'),
    require('node:crypto').createHash('md5').update('apphellosaltkey').digest('hex'),
  );
  const youdao = buildRequest('youdao', 'hello', 'automaticToChinese', settings, options).value;
  assert.equal(
    new URLSearchParams(youdao.body).get('sign'),
    require('node:crypto').createHash('sha256').update('apphellosalt1704164645key').digest('hex'),
  );
  assert.match(
    buildRequest('tencent', 'hello', 'automaticToChinese', settings, options).value.headers.Authorization,
    /^TC3-HMAC-SHA256 Credential=app\/2024-01-02\/tmt\/tc3_request, SignedHeaders=content-type;host, Signature=[a-f0-9]{64}$/,
  );
});
test('endpoint and credential validation follow Swift constraints', () => {
  assert.equal(
    validateSettings('azureOpenAI', { endpoint: 'https://example.test?api-version=bad', model: 'm', secret: 's' })
      .error,
    'invalidEndpoint',
  );
  assert.equal(validateSettings('deepSeek', { secret: 's', model: 'bad model' }).error, 'invalidCredentials');
  assert.equal(
    validateSettings('tencent', { account: 'a', secret: 's', region: 'bad region' }).error,
    'invalidCredentials',
  );
  assert.equal(
    providerEndpoint('deepLX', { endpoint: 'http://localhost:8080/translate/' }).toString(),
    'http://localhost:8080/translate/',
  );
  assert.equal(
    buildRequest('niuTrans', '语'.repeat(1667), 'automaticToChinese', { secret: 's' }).error,
    'tooLong',
  );
});
