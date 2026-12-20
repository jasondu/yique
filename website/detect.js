// Only the root negotiates language. Explicit links always win.
(() => {
  const locales = ['en', 'zh-CN', 'zh-TW', 'ja', 'ko'];
  function match(tag) {
    const [base, ...parts] = tag.toLowerCase().split(/[-_]/);
    if (base === 'zh') {
      if (parts.includes('hans')) return 'zh-CN';
      return parts.some(part => ['tw', 'hk', 'hant', 'mo'].includes(part)) ? 'zh-TW' : 'zh-CN';
    }
    return locales.includes(base) ? base : null;
  }
  let saved;
  try { saved = localStorage.getItem('yique.locale'); } catch { /* Storage may be disabled. */ }
  const preferred = (navigator.languages || [navigator.language]).map(match).find(Boolean);
  const locale = locales.includes(saved) ? saved : preferred || 'en';
  location.replace('./' + locale + '/' + location.search + location.hash);
})();
