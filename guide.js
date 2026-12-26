'use strict';

const root = document.documentElement;
const nav = document.querySelector('#contents');
const toggle = document.querySelector('aside button');
const search = nav.querySelector('input');
const language = document.querySelector('.lang');
const progress = document.querySelector('.progress');
const compact = matchMedia('(max-width: 820px)');
const chapters = [...nav.querySelectorAll('a')].map(link => {
  const section = document.getElementById(link.hash.slice(1));
  return { link, section, text: section.textContent.toLowerCase() };
});
let current;

function setMenu(open) {
  toggle.hidden = !compact.matches;
  toggle.setAttribute('aria-expanded', String(open));
  nav.hidden = compact.matches && !open;
}

function filterChapters() {
  const terms = search.value.trim().toLowerCase().split(/\s+/);
  for (const { link, text } of chapters) link.hidden = !terms.every(term => text.includes(term));
  nav.querySelector('[role=status]').hidden = chapters.some(chapter => !chapter.link.hidden);
  nav.scrollTop = 0;
}

function update() {
  const end = Math.max(1, root.scrollHeight - innerHeight);
  progress.style.transform = 'scaleX(' + Math.max(0, Math.min(1, scrollY / end)) + ')';
  const line = parseFloat(getComputedStyle(chapters[0].section).scrollMarginTop) + 8;
  const next = scrollY >= end - 1 ? chapters.at(-1) :
    chapters.findLast(({ section }) => section.getBoundingClientRect().top <= line);
  if (next === current) return;
  current?.link.removeAttribute('aria-current');
  current = next;
  language.hash = next?.link.hash || '';
  toggle.querySelector('span').textContent = next?.link.lastChild.textContent || '';
  if (!next) return;
  next.link.setAttribute('aria-current', 'location');
  if (!compact.matches && !search.value && !nav.contains(document.activeElement)) {
    const row = next.link.getBoundingClientRect();
    const box = nav.getBoundingClientRect();
    if (row.bottom > box.bottom) nav.scrollTop += row.bottom - box.bottom;
    if (row.top < box.top) nav.scrollTop += row.top - box.top;
    if (next === chapters[0]) nav.scrollTop = 0;
  }
}

root.classList.add('enhanced');
search.parentElement.hidden = false;
setMenu(false);
toggle.addEventListener('click', () => setMenu(nav.hidden));
compact.addEventListener('change', () => setMenu(false));
search.addEventListener('input', filterChapters);
search.addEventListener('keydown', event => {
  if (event.key === 'Enter' && !event.isComposing) nav.querySelector('a:not([hidden])')?.click();
});
nav.addEventListener('click', event => {
  const link = event.target.closest('a');
  if (!link || event.metaKey || event.ctrlKey || event.shiftKey) return;
  if (compact.matches && search.value) {
    search.value = '';
    filterChapters();
  }
  setMenu(false);
  document.getElementById(link.hash.slice(1)).focus({ preventScroll: true });
});
document.addEventListener('keydown', event => {
  if (event.key !== 'Escape' || event.isComposing) return;
  if (search.value && nav.contains(event.target)) {
    event.preventDefault();
    search.value = '';
    filterChapters();
  } else if (compact.matches && !nav.hidden) {
    setMenu(false);
    toggle.focus();
  }
});
document.addEventListener('pointerdown', event => {
  if (compact.matches && !event.target.closest('aside')) setMenu(false);
});
window.addEventListener('scroll', update, { passive: true });
window.addEventListener('resize', update);
window.addEventListener('pageshow', update);
update();
