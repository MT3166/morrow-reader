const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createDoubaoSession, endpoint } = require('../doubao-session.cjs');

function fixture() {
  const queries = [];
  const requests = [];
  const names = new Set();
  const session = {
    cookies: { async get(filter) { queries.push(filter); return names.has(filter.name) ? [{ name: filter.name }] : []; } },
    async fetch(url, options) { requests.push({ url, options }); return new Response('ok'); },
  };
  return { login: createDoubaoSession(session), queries, requests, names };
}

test('reports local sign-in status using only cookies scoped to the Doubao endpoint', async () => {
  const { login, queries, names } = fixture();
  assert.equal(await login.isSignedIn(), false);
  names.add('sessionid');
  assert.equal(await login.isSignedIn(), true);
  assert.ok(queries.every(query => query.url === endpoint));
});

test('attaches browser-managed credentials only to the fixed Doubao translation endpoint', async () => {
  const { login, requests } = fixture();
  const response = await login.fetch(`${endpoint}?language=zh`, { method: 'POST', body: '{}' });
  assert.equal(await response.text(), 'ok');
  assert.equal(requests[0].options.credentials, 'include');
  assert.equal(requests[0].options.redirect, 'error');
  await assert.rejects(login.fetch('https://example.test/translate', { method: 'POST' }));
  assert.equal(requests.length, 1);
});
