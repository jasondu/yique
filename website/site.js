const one = selector => document.querySelector(selector);
const all = selector => Array.from(document.querySelectorAll(selector));

const navToggle = one('.mobile-nav');
const openLabel = navToggle.getAttribute('aria-label');
const locale = one('#locale');
locale.addEventListener('change', () => {
  const selected = locale.selectedOptions[0];
  try { localStorage.setItem('yique.locale', selected.lang); } catch { /* Navigation still works. */ }
  location.assign(selected.value + location.search + location.hash);
});
window.addEventListener('pageshow', () => {
  locale.value = [...locale.options].find(option => option.lang === document.documentElement.lang).value;
});
function toggleNav(open) {
  navToggle.setAttribute('aria-expanded', String(open));
  navToggle.setAttribute('aria-label', open ? document.body.dataset.dismiss : openLabel);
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

const stage = one('#example');
const languages = one('#languages');
const from = languages.firstChild.textContent.trim();
const to = languages.lastChild.textContent.trim();
const examples = {
  read: ['.article', 'fieldnotes.example', one('#result').textContent],
  screen: ['.photo', 'landscape.jpg', stage.dataset.shot],
  type: ['.mail', stage.dataset.mail, stage.dataset.sent]
};
const tabs = all('[role="tab"]');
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
  const writing = mode === 'type';
  one('#result').lang = writing ? one('.page').lang : document.documentElement.lang;
  languages.firstChild.textContent = (writing ? to : from) + ' ';
  languages.lastChild.textContent = ' ' + (writing ? from : to);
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

const scenes = all('#models .segments button');
scenes.forEach(button => button.addEventListener('click', () => {
  if (button.getAttribute('aria-pressed') === 'true') return;
  scenes.forEach(option => {
    const selected = option === button;
    const sample = document.getElementById(option.getAttribute('aria-controls'));
    option.setAttribute('aria-pressed', String(selected));
    sample.hidden = !selected;
    if (selected) animate(sample);
  });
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
  const idleLabel = label.textContent;
  label.setAttribute('aria-live', 'polite');
  button.addEventListener('click', async () => {
    const source = document.getElementById(button.dataset.copy);
    try {
      await navigator.clipboard.writeText(source.textContent);
      label.textContent = document.body.dataset.copied;
    } catch {
      const range = document.createRange();
      range.selectNodeContents(source);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      label.textContent = document.body.dataset.manual;
    }
    clearTimeout(timer);
    timer = setTimeout(() => { label.textContent = idleLabel; }, 2100);
  });
});
