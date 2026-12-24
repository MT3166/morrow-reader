const assert = require('node:assert/strict');
const { test } = require('node:test');
const core = require('../../Sources/MorrowReader/Resources/translation-core.js');

function request(provider, text, source = 'auto', target = 'zh', settings) {
  return core.request(provider, text, source, target, settings).value;
}

test('Google encodes the selection and maps explicit source and target languages', () => {
  const google = request('google', "A + B & C?!*'()", 'zh', 'en');
  assert.equal(google.url, 'https://translate.googleapis.com/translate_a/t?client=gtx&dt=t&sl=zh-CN&tl=en');
  assert.equal(google.body, 'q=A%20%2B%20B%20%26%20C%3F%21%2A%27%28%29');
  assert.equal(google.method, 'POST');
  assert.equal(core.parse('google', '[["A &amp; B","en"]]').value, 'A & B');
});

test('Bing sends a string array and omits the source when detecting it', () => {
  const bing = request('bing', 'Reader');
  assert.equal(bing.url, 'https://edge.microsoft.com/translate/translatetext?to=zh-Hans&isEnterpriseClient=false');
  assert.deepEqual(JSON.parse(bing.body), ['Reader']);
  assert.match(request('bing', '书', 'zh', 'en').url, /&from=zh-Hans$/);
  assert.equal(core.parse('bing', '[{"translations":[{"text":" 读者 "}]}]').value, '读者');
});

test('Bilibili uses its configured model, role, language prompt and request options', () => {
  const bilibili = request('bilibili', '书', 'zh', 'en');
  assert.equal(bilibili.url, 'https://index-translate.bilibili.com/v1/chat/completions');
  assert.equal(bilibili.headers['User-Agent'], 'Index-Translate-Client/1.0');
  assert.equal(bilibili.headers.Authorization, undefined);
  assert.deepEqual(JSON.parse(bilibili.body), {
    model: 'Index-Translate-35B-A3B',
    messages: [{ role: 'user', content: '请将以下简体中文文本翻译为英语，直接输出翻译结果，不要进行任何解释。\n\n书' }],
    stream: true, temperature: 0, max_tokens: 4096, chat_template_kwargs: { enable_thinking: false },
  });
  const configured = request('bilibili', '书', 'zh', 'en', { model: 'Index-Translate-2B', secret: 'local-test' });
  assert.equal(configured.headers.Authorization, 'Bearer local-test');
  assert.equal(JSON.parse(configured.body).model, 'Index-Translate-2B');
  assert.equal(core.parse('bilibili', '{"choices":[{"message":{"content":" Reader "}}]}').value, 'Reader');
});

test('protocols reject oversized input, malformed responses, and truncated output', () => {
  assert.equal(core.request('google', '🀄'.repeat(901), 'auto', 'zh').error, 'tooLong');
  assert.equal(core.request('bilibili', '文'.repeat(4001), 'auto', 'zh').error, 'tooLong');
  assert.equal(core.parse('bilibili', '{"choices":[{"finish_reason":"length"}]}').error, 'tooLong');
  assert.equal(core.parse('bing', '{"error":{"code":429}}').error, 'rateLimit');
  assert.equal(core.parse('google', '<html>').error, 'invalidResponse');
  assert.equal(core.parse('google', '[[" "]]').error, 'invalidResponse');
  assert.equal(core.statusFailure(412), 'blocked');
});
