const one = selector => document.querySelector(selector);
const all = selector => Array.from(document.querySelectorAll(selector));

const navToggle = one('.mobile-nav');
function toggleNav(open) {
  navToggle.setAttribute('aria-expanded', String(open));
  navToggle.setAttribute('aria-label', open ? '收起导航' : '展开导航');
  navToggle.querySelector('use').setAttribute('href', open ? '#close' : '#menu');
  one('#nav').classList.toggle('open', open);
}
navToggle.addEventListener('click', () => toggleNav(!one('#nav').classList.contains('open')));
document.addEventListener('click', event => {
  if (!navToggle.contains(event.target)) toggleNav(false);
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && one('#nav').classList.contains('open')) {
    toggleNav(false);
    navToggle.focus();
  }
});

const examples = {
  read: ['.article', 'fieldnotes.example', '越是安静，越能察觉细微之处。'],
  screen: ['.photo', 'landscape.jpg', '走一条风景更美的路吧。'],
  type: ['.mail', '新邮件', 'The issue is fixed. Could you check again?']
};
const tabs = all('[role="tab"]');
const stage = one('#example');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
function animate(view) {
  if (reducedMotion.matches || !view.animate) return;
  view.animate([{ opacity: .15, transform: 'translateY(7px)' }, { opacity: 1, transform: 'none' }],
    { duration: 260, easing: 'ease-out' });
}
function switchTab(tab) {
  const mode = tab.dataset.mode;
  const [selector, title, translation] = examples[mode];
  tabs.forEach(item => {
    item.setAttribute('aria-selected', String(item === tab));
    item.tabIndex = item === tab ? 0 : -1;
  });
  stage.dataset.mode = mode;
  stage.setAttribute('aria-labelledby', tab.id);
  all('.page > div').forEach(view => { view.hidden = !view.matches(selector); });
  one('#address').textContent = title;
  one('#result').textContent = translation;
  one('#result').lang = mode === 'type' ? 'en' : 'zh-CN';
  const languages = one('#languages');
  languages.firstChild.textContent = mode === 'type' ? '简体中文 ' : '英语 ';
  languages.lastChild.textContent = mode === 'type' ? ' 英语' : ' 简体中文';
  animate(one(selector));
  animate(one('.translation'));
}
tabs.forEach((tab, index) => {
  tab.addEventListener('click', () => switchTab(tab));
  tab.addEventListener('keydown', event => {
    const next = { ArrowRight: index + 1, ArrowLeft: index - 1, Home: 0, End: tabs.length - 1 }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    const target = tabs[(next + tabs.length) % tabs.length];
    switchTab(target);
    target.focus();
  });
});

const samples = {
  daily: ['Apple 本地翻译', 'API 超时问题（E504）已修复。你能再检查一下吗？'],
  code: ['本机模型 · 保留接口名和错误码', '已修复 API 超时错误（E504）。请重新验证。'],
  mail: ['DeepSeek · 简洁、礼貌', '我们已修复 API 超时问题（E504），能否请您再验证一下？']
};
all('[data-scene]').forEach(button => button.addEventListener('click', () => {
  const scene = button.dataset.scene;
  all('[data-scene]').forEach(option => option.setAttribute('aria-pressed', String(option === button)));
  one('#model-name').textContent = samples[scene][0];
  one('#sample-output').textContent = samples[scene][1];
  one('#alternate').hidden = scene !== 'mail';
  animate(one('.sample-output'));
}));

all('[data-dialog]').forEach(trigger => trigger.addEventListener('click', () => {
  trigger.closest('dialog')?.close();
  const dialog = document.getElementById(trigger.dataset.dialog);
  dialog.showModal();
  dialog.scrollTop = 0;
}));
all('dialog').forEach(dialog => {
  dialog.querySelector('.dismiss').addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', event => {
    if (event.target !== dialog) return;
    const rect = dialog.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right ||
        event.clientY < rect.top || event.clientY > rect.bottom) dialog.close();
  });
});
all('[data-copy]').forEach(button => {
  let timer;
  const label = button.querySelector('span');
  label.setAttribute('aria-live', 'polite');
  button.addEventListener('click', async () => {
    const source = document.getElementById(button.dataset.copy);
    try {
      await navigator.clipboard.writeText(source.textContent);
      label.textContent = '已复制';
    } catch {
      const range = document.createRange();
      range.selectNodeContents(source);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      label.textContent = '请手动复制';
    }
    clearTimeout(timer);
    timer = setTimeout(() => { label.textContent = '复制'; }, 2100);
  });
});
