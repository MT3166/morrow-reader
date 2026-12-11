'use strict';

const signInURL = 'https://www.doubao.com/';
const endpoint = `${signInURL}samantha/plugin/stream_article_translate`;
const sessionNames = ['sessionid', 'sessionid_ss'];

function isSessionCookie(cookie) {
  return sessionNames.includes(cookie.name) && /^\.?([^.]+\.)*doubao\.com$/i.test(cookie.domain);
}

function canNavigate(url) {
  try {
    const destination = new URL(url);
    return destination.protocol === 'https:' && !destination.port && !destination.username && !destination.password &&
      (destination.hostname === 'doubao.com' || destination.hostname.endsWith('.doubao.com'));
  } catch { return false; }
}

function createDoubaoSession(session) {
  return {
    async isSignedIn() {
      for (const name of sessionNames) {
        if ((await session.cookies.get({ url: endpoint, name })).length) return true;
      }
      return false;
    },
    async fetch(url, options) {
      const address = new URL(url);
      if (`${address.origin}${address.pathname}` !== endpoint || !canNavigate(url) || address.hash || options.method !== 'POST') {
        throw new Error('Unexpected Doubao translation endpoint');
      }
      return session.fetch(address.href, { ...options, credentials: 'include', redirect: 'error' });
    },
  };
}

module.exports = { signInURL, endpoint, canNavigate, isSessionCookie, createDoubaoSession };
