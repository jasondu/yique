const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const code = fs.readFileSync('.build/site/detect.js', 'utf8');
for (const [languages, saved, locale] of [
  [['ja-JP'], null, 'ja'], [['zh-HK'], null, 'zh-TW'], [['zh-Hant'], null, 'zh-TW'],
  [['zh-Hans-TW'], null, 'zh-CN'], [['zh'], null, 'zh-CN'], [['fr', 'ko-KR'], null, 'ko'],
  [['de'], null, 'en'], [['en'], 'ja', 'ja'], [['ko'], 'https://example.org', 'ko'],
  [['ja'], 'blocked', 'ja']
]) {
  let destination;
  vm.runInNewContext(code, {
    navigator: { languages },
    localStorage: { getItem() { if (saved === 'blocked') throw new Error(); return saved; } },
    location: { hash: '#faq', search: '?preview', replace(url) { destination = url; } }
  });
  assert.equal(destination, './' + locale + '/?preview#faq');
}
console.log('PASS 10 regional language, fallback, saved preference and redirect tests');
