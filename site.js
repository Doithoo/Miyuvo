'use strict';
const one = (s) => document.querySelector(s);
const all = (s) => [...document.querySelectorAll(s)];
const hero = one('.hero');
const audio = one('audio');
const seek = one('.wave input');
const volume = one('.volume input');
const canvas = one('.wave canvas');
const ctx = canvas.getContext('2d');
const playButtons = [
  one('#disc'),
  one('.play'),
  one('.mini-play'),
  one('.sample-play'),
  one('.inside-play'),
  one('.visual-play'),
  one('.tray-play'),
  one('.replay'),
];
const mini = one('.mini');
const spectrum = one('.spectrum').getContext('2d');
const spectra = new Map();
const studio = one('.studio');
const meter = one('.equalizer canvas').getContext('2d');
let studioOnScreen = false,
  sceneOnScreen = false;
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
let lights = 0;
let lastDraw = 0;
let outside = false;
const menu = one('.hamburger');
const nav = one('nav');
const period = () => [0, 1, 2, 1, 0][index];
const tabs = one('.tabs');
const motion = one('.motion');
const root = document.documentElement;
const motionOff = () => reduceMotion.matches || root.classList.contains('still');
const suspended = () => document.hidden || !!one('dialog[open]');
let energy = 0;
const screens = all('[data-screen]');
const chapters = all('[data-chapter]');
let english = root.lang === 'en';
let page = 'tracks';
let light = false;
let index = 0;
let waveform = [];
let frame = 0;
let onscreen = true;
let lastVolume = Number(volume.value);
let pendingSeek = null;
let generation = 0;

// The same three times of day appear in both languages. No timer runs when
// the hero is out of view. Selecting a record cues its own line immediately.
const mark = one('.wordmark');
const letters = all('.letter');
const moments = all('.times > span');
let moment = 0;
let waitForLyric = 7.5;

mark.addEventListener('animationend', (event) => {
  if (event.target.classList.contains('spark')) mark.classList.remove('writing');
});
for (const word of moments) {
  word.addEventListener('animationend', () => word.classList.remove('leave', 'cue'));
}
function showMoment(next, animate) {
  const last = moment;
  moment = next;
  waitForLyric = 9;
  for (const [i, word] of moments.entries()) {
    word.classList.toggle('active', i === moment);
    word.classList.toggle('cue', animate && last !== moment && i === moment);
    word.classList.toggle('leave', animate && last !== moment && i === last);
  }
}
function waveLetters() {
  if (motionOff() || !onscreen || suspended() || mark.classList.contains('writing')) return;
  for (const [i, letter] of letters.entries()) {
    const delay = i * 0.075 + 0.01;
    reveal(
      letter,
      [
        { offset: 0, translate: '0 0', rotate: '0deg' },
        { offset: delay, translate: '0 0', rotate: '0deg' },
        { offset: delay + 0.2, translate: '0 -10px', rotate: '-2deg' },
        { offset: delay + 0.41, translate: '0 2px', rotate: '1deg' },
        { offset: delay + 0.6, translate: '0 0', rotate: '0deg' },
        { offset: 1, translate: '0 0', rotate: '0deg' },
      ],
      1140,
      'cubic-bezier(.32,0,.58,1)',
    );
  }
}
mark.addEventListener('pointerenter', (event) => {
  if (event.pointerType === 'mouse') waveLetters();
});
function advanceLyric(elapsed) {
  if (!audio.paused || audio.currentTime > 0 || index !== 0) return;
  waitForLyric -= elapsed;
  if (waitForLyric <= 0) {
    showMoment((moment + 1) % moments.length, true);
  }
}
// Feed six widely spaced bands from the existing preview spectrum to the
// six letters. Smooth the attack and release to keep the name legible.
const bands = [0, 3, 7, 11, 20, 26];
const amplitudes = letters.map(() => 0);
const lastStep = letters.map(() => 0);
function playLetters(levels, base) {
  letters.forEach((letter, i) => {
    const band = base + bands[i];
    const volume = ((levels[band] || 0) + (levels[band + 1] || 0)) / 510;
    amplitudes[i] += (volume - amplitudes[i]) * 0.26;
    const lift = amplitudes[i];
    const step = Math.round(lift * 15);
    if (step !== lastStep[i]) {
      letter.style.transform =
        'translateY(' + -step / 4 + 'px) scaleY(' + (1 + step * 0.0015).toFixed(3) + ')';
      lastStep[i] = step;
    }
  });
}
function settleLetters() {
  amplitudes.fill(0);
  lastStep.fill(0);
  for (const letter of letters) letter.style.transform = '';
}

function icon(el, id) {
  el.querySelector('use').setAttribute('href', '#' + id);
}
function label(el, zh, en) {
  const text = english ? en : zh;
  el.setAttribute('aria-label', text);
  if (el.id !== 'disc') el.title = text;
}
function translate() {
  document.documentElement.lang = english ? 'en' : 'zh-CN';
  const language = one('.lang');
  const guide = english ? 'guide-en.html' : 'guide.html';
  const guideBase = location.protocol === 'file:' && !one('link[rel="canonical"]')
    ? 'https://doithoo.github.io/Miyuvo/' : '';
  for (const link of all('.guide-link')) link.href = guideBase + guide;
  const published = one('link[rel="canonical"]');
  const description = one('meta[name=description]');
  description.dataset.descriptionZh ??= description.content;
  description.content = english ? description.dataset.descriptionEn : description.dataset.descriptionZh;
  if (published) {
    const current = one(english ? 'link[hreflang=en]' : 'link[hreflang=zh-Hans]');
    published.href = current.href;
    one('meta[property="og:url"]').content = current.href;
    one('meta[property="og:locale"]').content = english ? 'en_US' : 'zh_CN';
    one('meta[property="og:locale:alternate"]').content = english ? 'zh_CN' : 'en_US';
    one('meta[property="og:image"]').content = one('meta[name="twitter:image"]').content = new URL(
      english ? 'assets/share-en.jpg' : 'assets/share.jpg',
      current.href,
    ).href;
    language.href = english ? './' : 'en.html';
    language.hreflang = english ? 'zh-Hans' : 'en';
  }
  for (const el of all('[data-en]')) {
    el.dataset.zh ??= el.textContent;
    el.textContent = english ? el.dataset.en : el.dataset.zh;
  }
  for (const el of all('[data-label]')) {
    el.dataset.original ??= el.getAttribute('aria-label');
    el.setAttribute('aria-label', english ? el.dataset.label : el.dataset.original);
  }
  if (published) {
    for (const field of ['title', 'description']) {
      const text = field === 'title' ? document.title : description.content;
      one('meta[property="og:' + field + '"]').content = one('meta[name="twitter:' + field + '"]').content =
        text;
    }
  }
  if (published && one('script[type="application/ld+json"]')) {
    const data = one('script[type="application/ld+json"]');
    const graph = JSON.parse(data.textContent);
    const [app, faq] = graph['@graph'];
    if (faq.inLanguage !== root.lang) {
      app.description = description.content;
      app.image = one('meta[property="og:image"]').content;
      faq['@id'] = published.href + '#faq';
      faq.inLanguage = root.lang;
      all('#faq details').forEach((item, i) => {
        faq.mainEntity[i].name = item.querySelector('summary').textContent.trim();
        faq.mainEntity[i].acceptedAnswer.text = item.querySelector('p').textContent.trim();
      });
      data.textContent = JSON.stringify(graph);
    }
  }
  one('.lang span').textContent = english ? '中文' : 'EN';
  one('.lang').setAttribute('aria-label', english ? '切换到中文' : 'Switch to English');
  refreshLanguage();
  playerState();
  updateVolume();
  showScreen();
  scheduleWindow();
  motionLabel();
}
one('.lang').onclick = (event) => {
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  // Keep the shared audio element playing. Both language URLs have static HTML.
  if (one('link[rel="canonical"]') && location.protocol !== 'file:') {
    const to = new URL(one('.lang').href);
    to.search = location.search;
    to.hash = location.hash;
    history.replaceState(history.state, '', to);
  }
  english = !english;
  try {
    localStorage.setItem('miyuvo.lang', english ? 'en' : 'zh');
  } catch {}
  translate();
};
function menuOpen(open) {
  nav.classList.toggle('visible', open);
  menu.setAttribute('aria-expanded', String(open));
}
menu.onclick = () => {
  expandMini(false);
  const open = !nav.classList.contains('visible');
  menuOpen(open);
  if (open && menu.matches(':focus-visible')) nav.querySelector('a').focus();
};
document.addEventListener('click', (event) => {
  if (!menu.contains(event.target)) menuOpen(false);
});
document.addEventListener('keydown', (event) => {
  if (
    event.code === 'Space' &&
    !event.repeat &&
    event.target === document.body &&
    !one('dialog[open]') &&
    (onscreen || !mini.hidden || onstage.size > 0 || sceneOnScreen || endVisible)
  ) {
    event.preventDefault();
    if (audio.paused) play();
    else audio.pause();
  }
  if (event.key === 'Escape' && nav.classList.contains('visible')) {
    menuOpen(false);
    menu.focus();
  }
});
document.addEventListener('focusin', (e) => {
  if (!e.target.closest('header')) menuOpen(false);
});
for (const button of all('[data-open]')) {
  button.onclick = () => {
    const modal = document.getElementById(button.dataset.open);
    if (nav.classList.contains('visible')) {
      menuOpen(false);
      menu.focus();
    }
    one('dialog[open]')?.close();
    if (modal.id === 'download') {
      one('.copy-status').textContent = '';
      one('.manual-link').hidden = true;
    }
    if (modal.id === 'zoom') {
      const big = modal.querySelector('img');
      const scene = button.dataset.preview;
      big.dataset.preview = scene;
      big.src = 'assets/' + scene + '-' + (light ? 'light' : 'dark') + '.webp';
      const captions = {
        listening: choose('沉浸播放', 'Now playing'),
        tracks: choose('智能歌单 · 长篇曲目', 'Smart playlist · Long plays'),
        journal: choose('音乐足迹', 'Listening history'),
      };
      big.alt = 'Miyuvo · ' + captions[scene] + choose(' · Mac 应用原图', ' · Mac screenshot');
      one('.zoom-title span').textContent =
        captions[scene] + choose(' · Mac 应用原图', ' · Mac screenshot');
      big.onload = resetZoom;
    }
    modal.showModal();
    if (modal.id === 'zoom') resetZoom();
    modal.scrollTop = 0;
    updateMotion();
  };
}
for (const modal of all('dialog')) {
  modal.addEventListener('close', updateMotion);
  modal.querySelector('.close').onclick = () => modal.close();
  modal.onclick = (e) => {
    if (e.target !== modal) return;
    const rect = modal.getBoundingClientRect();
    if (e.clientX < rect.left || e.clientX > rect.right || e.clientY < rect.top || e.clientY > rect.bottom)
      modal.close();
  };
}
for (const link of all('.chapters a')) link.onclick = () => one('#catalog').close();
function positionTab() {
  const selected = tabs.querySelector('[aria-pressed=true]');
  tabs.style.setProperty('--left', selected.offsetLeft + 'px');
  tabs.style.setProperty('--width', selected.offsetWidth + 'px');
  tabs.classList.add('ready');
}
function selectChapter(i) {
  const next = screens[i].dataset.screen;
  if (next === page) return;
  const direction = Math.sign(i - screens.findIndex((tab) => tab.dataset.screen === page));
  page = next;
  showScreen(direction);
}
function showScreen(direction = 0) {
  for (const tab of screens) tab.setAttribute('aria-pressed', String(tab.dataset.screen === page));

  for (const copy of chapters) copy.hidden = copy.dataset.chapter !== page;
  one('#library').dataset.scene = page;
  if (direction && !motionOff()) {
    reveal(
      one('[data-chapter]:not([hidden])'),
      {
        opacity: [0.05, 1],
        transform: ['translateY(' + direction * 19 + 'px)', 'translateY(0)'],
      },
      540,
    );
  }
  positionTab();
  root.classList.toggle('paper', light);
  one('#rules').hidden = page !== 'tracks';
  one('#days').hidden = page !== 'journal';
  one('#library .enlarge').dataset.preview = page;
  for (const control of all('.scheme')) {
    icon(control, light ? 'moon' : 'sun');
    label(control, light ? '切换至深色预览' : '切换至浅色预览', light ? 'Dark preview' : 'Light preview');
  }
  if (direction && !motionOff())
    reveal(
      one('.library-pane:not([hidden])'),
      { opacity: [0, 1], transform: ['translateX(' + direction * 20 + 'px)', 'none'] },
      420,
    );
}
for (const tab of screens)
  tab.onclick = () => {
    tab.focus({ preventScroll: true });
    openChapter(tab.dataset.screen);
  };
tabs.addEventListener('keydown', (e) => {
  const i = screens.indexOf(e.target);
  if (i < 0 || !['ArrowRight', 'ArrowLeft', 'Home', 'End'].includes(e.key)) return;
  e.preventDefault();
  const next =
    e.key === 'Home'
      ? 0
      : e.key === 'End'
        ? screens.length - 1
        : (i + (e.key === 'ArrowRight' ? 1 : -1) + screens.length) % screens.length;
  screens[next].click();
});
for (const control of all('.scheme'))
  control.onclick = () => {
    light = !light;
    showScreen();
  };
// Only the verified loopback preview can offer a local disk image.
function setupDownload() {
  const link = one('.package');
  const file = 'Miyuvo-4.7.4-arm64.dmg';
  if (
    link.hasAttribute('data-workspace') &&
    (location.protocol === 'file:' ||
      (['localhost', '127.0.0.1', '[::1]'].includes(location.hostname) && location.port === '4870'))
  ) {
    link.href = location.protocol === 'file:' ? '../dist/4.7.4/' + file : './' + file;
    link.download = file;
    link.removeAttribute('target');
    const note = one('.access');
    note.dataset.zh = '本机预览使用已核验的安装包。分享链接指向 GitHub 发行页。';
    note.dataset.en = 'This preview uses the verified local DMG. Shared links point to GitHub Releases.';
  }
}

function clock(seconds) {
  const n = Math.max(0, Math.floor(seconds));
  return Math.floor(n / 60) + ':' + String(n % 60).padStart(2, '0');
}
function sizeWave() {
  const width = canvas.clientWidth,
    height = canvas.clientHeight;
  const scale = Math.min(3, window.devicePixelRatio || 1);
  canvas.width = Math.round(width * scale);
  canvas.height = Math.round(height * scale);
  ctx.setTransform(scale, 0, 0, scale, 0, 0);
  const samples = sessions[index].wave;
  const n = Math.min(samples.length, Math.max(1, Math.floor(width / 3.65)));
  const step = width / n;
  // Keep the waveform quiet without shrinking the seek target.
  const amplitude = Math.min(32, height - 6);
  waveform = Array.from({ length: n }, (_, i) => {
    const slice = samples.slice(
      Math.floor((i * samples.length) / n),
      Math.floor(((i + 1) * samples.length) / n),
    );
    const level = slice.reduce((a, b) => a + b, 0) / slice.length;
    const h = 2 + Math.pow(level / 100, 1.55) * amplitude;
    return [(i + 0.5) * step, (height - h) / 2, (height + h) / 2];
  });
  paintWave();
}
function paintWave() {
  const w = canvas.clientWidth;
  ctx.clearRect(0, 0, w + 1, canvas.clientHeight + 1);
  ctx.lineWidth = Math.min(2.4, (w / waveform.length) * 0.57);
  ctx.lineCap = 'round';
  const pos = (Number(seek.value) / Number(seek.max)) * w;
  for (const [x, y, bottom] of waveform) {
    ctx.strokeStyle = x <= pos ? '#ffffff' : '#88888d';
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x, bottom);
    ctx.stroke();
  }
}
function updatePosition() {
  const current = pendingSeek ?? audio.currentTime;
  seek.value = String(current);
  progressUI(current);
  if (!motionOff() && (!flight.hidden || room.classList.contains('visible') || sceneOnScreen)) {
    const angle = 8 + (13 * current) / Number(seek.max) + 'deg';
    if (!flight.hidden) flight.style.setProperty('--angle', angle);
    if (room.classList.contains('visible')) target.style.setProperty('--angle', angle);
    if (sceneOnScreen) theatre.style.setProperty('--angle', angle);
  }
  one('.elapsed').textContent = clock(current);
  seek.setAttribute('aria-valuetext', clock(current) + ' / ' + one('.duration').textContent);
  if (onscreen && !root.classList.contains('suspended')) {
    if (!motionOff()) hero.style.setProperty('--angle', 8 + (13 * current) / Number(seek.max) + 'deg');
    paintWave();
  }
}
// Precomputed 32-band samples at 20 Hz keep the player responsive even offline.
function addSpectrum(id, data) {
  spectra.set(
    id,
    Uint8Array.from(atob(data), (c) => c.charCodeAt(0)),
  );
  updateLights();
}
function drawLights(now) {
  lights = requestAnimationFrame(drawLights);
  if (now - lastDraw < 1000 / 30) return;
  lastDraw = now;
  const levels = spectra.get(sessions[index].id);
  const t = audio.currentTime * 20;
  const base = Math.floor(t) * 32,
    mix = t % 1;
  if (!levels) return;
  const intensity = (n) => ((levels[base + n] || 0) * (1 - mix) + (levels[base + n + 32] || 0) * mix) / 255;
  if (studioOnScreen) {
    if (graph) graph.analyser.getByteFrequencyData(graph.bins);
    const { width, height } = meter.canvas;
    meter.clearRect(0, 0, width, height);
    meter.fillStyle = 'rgba(207,220,250,.22)';
    // Draw a fine spectrum beneath the gain curve. The curve stays readable
    // when the user changes presets and the dots stay fixed to their levels.
    for (let j = 0; j < 96; j++) {
      const f = (j * 31) / 95,
        band = Math.floor(f);
      const amp = graph
        ? graph.bins[
            Math.min(1023, Math.round((2048 * 52 * Math.pow(245, j / 95)) / graph.context.sampleRate))
          ] / 255
        : intensity(band) * (1 - f + band) + intensity(Math.min(31, band + 1)) * (f - band);
      meter.fillRect(((j + 0.5) * width) / 96 - 1.55, height, 3.1, -height * (0.07 + 0.82 * amp));
    }
  }
  if (!onscreen) return;
  const { width: w, height: h } = spectrum.canvas;
  spectrum.clearRect(0, 0, w, h);
  playLetters(levels, base);
  energy += ((levels[base + 2] || 0) / 255 - energy) * 0.22;
  for (let j = 0; j < 78; j++) {
    const i = Math.round((j * 31) / 77);
    const amp = intensity(i);
    const size = (0.05 + amp * 0.8) * h * Math.sin((Math.PI * (j + 1)) / 99) ** 0.8;
    const bottom = h * 0.88;
    const glow = spectrum.createLinearGradient(0, bottom - size, 0, bottom);
    glow.addColorStop(0, 'rgba(240,244,255,0)');
    glow.addColorStop(0.66, 'rgba(244,248,255,.28)');
    glow.addColorStop(0.92, 'rgba(255,255,255,.82)');
    glow.addColorStop(1, 'rgba(255,255,255,.04)');
    spectrum.fillStyle = glow;
    for (const x of [(j + 0.5) * 6.72, w - (j + 1) * 6.72]) {
      spectrum.fillRect(x, bottom - size, 3.3, size);
    }
  }
}
function updateLights() {
  cancelAnimationFrame(lights);
  lights = 0;
  if ((!onscreen && !studioOnScreen && !sceneOnScreen) || audio.paused || motionOff() || suspended()) {
    energy = 0;
    settleLetters();
    return;
  }
  if (!onscreen) {
    energy = 0;
    settleLetters();
  }
  const id = sessions[index].id;
  if (!spectra.has(id)) {
    for (const context of [meter, spectrum])
      context.clearRect(0, 0, context.canvas.width, context.canvas.height);
    const script = document.createElement('script');
    script.src = 'assets/' + id + '-spectrum.js';
    spectra.set(id, null);
    document.head.append(script);
  }
  if ((onscreen || studioOnScreen) && spectra.get(id)) lights = requestAnimationFrame(drawLights);
}
function playerState() {
  const on = !audio.paused && !audio.ended;
  if (on && moment !== period() && !hero.classList.contains('playing'))
    showMoment(period(), onscreen && !motionOff() && !suspended());
  hero.classList.toggle('playing', on);
  studio.classList.toggle('playing', on);
  syncMini();
  syncPlayback(on);
  updateLights();
  for (const b of playButtons) {
    icon(b, on ? 'pause' : 'play');
    label(b, on ? '暂停试听' : '播放试听', on ? 'Pause preview' : 'Play preview');
  }
}
function updateVolume() {
  const level = audio.muted ? 0 : audio.volume;
  volume.value = String(level);
  volume.style.setProperty('--fill', level * 100 + '%');
  volume.setAttribute('aria-valuetext', Math.round(level * 100) + '%');
  one('.sample-volume').classList.toggle('muted', !level);
  for (const btn of [one('.volume button'), one('.sample-volume')]) {
    label(btn, level ? '静音' : '取消静音', level ? 'Mute' : 'Unmute');
    icon(btn, level ? 'vol' : 'mute');
  }
}
function fail() {
  const error = one('.player-error');
  error.hidden = false;
  one('.sample-error').hidden = false;
  error.textContent = english
    ? 'Could not load audio. Press play to retry.'
    : '试听音频加载失败，请点击播放重试。';
  one('.sample-error').textContent = error.textContent;
  audio.pause();
  playerState();
}
async function play() {
  const request = ++generation;
  one('.sample-error').hidden = one('.player-error').hidden = true;
  if (audio.error) audio.load();
  try {
    prepareEQ();
    await audio.play();
  } catch (e) {
    if (request === generation && e.name !== 'AbortError') fail();
  }
}
function switchTrack(delta, autoplay) {
  ++generation;
  audio.pause();
  index = (index + delta + sessions.length) % sessions.length;
  const track = sessions[index];
  showMoment(period(), onscreen && !motionOff() && !suspended());
  pendingSeek = null;
  one('.sample-error').hidden = one('.player-error').hidden = true;
  one('.studio-top strong').textContent =
    one('.mini strong').textContent =
    one('.track strong').textContent =
      track.title;
  for (const disc of all('.turn,.wax i,.vinyl i,.mini img')) {
    for (const a of disc.getAnimations()) if (a.animationName === 'revolve') a.currentTime = 0;
  }
  one('.tray-track img').src =
    one('.studio-top img').src =
    one('.mini img').src =
    one('.label').src =
    one('.track img').src =
      'assets/' + track.id + '.webp';
  audio.src = 'assets/' + track.id + '.mp3';
  seek.max = String(track.duration);
  one('.duration').textContent = clock(track.duration);
  refreshTrack();
  updatePosition();
  sizeWave();
  if (!motionOff() && onscreen) {
    reveal(
      one('.track'),
      { opacity: [0.1, 1], transform: ['translateX(' + delta * 16 + 'px)', 'translateX(0)'] },
      430,
    );
    reveal(
      one('.label'),
      { opacity: [0.4, 1], transform: ['scale(1.3) rotate(-20deg)', 'scale(1) rotate(0deg)'] },
      650,
    );
    reveal(canvas, { transform: ['scaleY(.14)', 'scaleY(1)'] }, 550);
  }
  playerState();
  if (autoplay) play();
}
for (const b of playButtons) b.onclick = () => (audio.paused ? play() : audio.pause());
one('.mini-stop').onclick = () => {
  audio.pause();
  previewStarted = false;
  syncMini();
  one('header .brand').focus({ preventScroll: true });
};
for (const b of all('.mini-next,.next,.sample-next')) b.onclick = () => switchTrack(1, !audio.paused);
for (const b of all('.prev,.sample-prev')) b.onclick = () => switchTrack(-1, !audio.paused);
audio.addEventListener('ended', () => {
  if (index < sessions.length - 1) switchTrack(1, true);
  else playerState();
});
for (const evt of ['play', 'pause', 'playing']) audio.addEventListener(evt, playerState);
audio.addEventListener('error', fail);
audio.addEventListener('timeupdate', updatePosition);
audio.addEventListener('loadedmetadata', () => {
  if (pendingSeek !== null) {
    audio.currentTime = pendingSeek;
    pendingSeek = null;
  }
  updatePosition();
});
seek.oninput = () => jump(Number(seek.value));
function jump(s) {
  if (audio.readyState === 0) {
    if (pendingSeek === null) audio.load();
    pendingSeek = s;
  } else audio.currentTime = s;
  updatePosition();
}
audio.volume = lastVolume;
volume.oninput = () => {
  const v = Number(volume.value);
  if (v > 0) lastVolume = v;
  audio.muted = false;
  audio.volume = v;
  updateVolume();
};
audio.addEventListener('volumechange', updateVolume);
one('.sample-volume').onclick = one('.volume button').onclick = () => {
  if (!audio.volume || audio.muted) {
    audio.volume = lastVolume;
    audio.muted = false;
  } else audio.muted = true;
  updateVolume();
};
new ResizeObserver(() => {
  cancelAnimationFrame(frame);
  frame = requestAnimationFrame(sizeWave);
}).observe(canvas);
new IntersectionObserver(
  ([entry]) => {
    onscreen = entry.isIntersecting;
    hero.classList.toggle('offstage', !onscreen);
    updateLights();
    syncCurrent();
    if (onscreen) updatePosition();
  },
  { rootMargin: '-54px 0px 0px' },
).observe(hero);
const transitions = new Map();
function reveal(el, keyframes, duration, easing = 'cubic-bezier(.2,.76,.21,1)') {
  transitions.get(el)?.cancel();
  const effect = el.animate(keyframes, { duration, easing });
  transitions.set(el, effect);
  const forget = () => {
    if (transitions.get(el) === effect) transitions.delete(el);
  };
  effect.onfinish = effect.oncancel = forget;
  return effect;
}

new ResizeObserver(positionTab).observe(tabs);

// Draw a small band of travelling filaments through the valley. The mountains
// stay still. No audio is opened until a visitor presses play or seeks.
const compact = matchMedia('(max-width:760px), (max-width:1000px) and (orientation:portrait)');
const valley = one('.stage .current');
const outro = one('.outro .current');
let endVisible = false;
let currentFrame = 0;
let tick = 0,
  lastTime = 0;
let pointerY = 0,
  drift = 0;
const clamp = (n) => Math.min(1, Math.max(0, n));
function smooth(n) {
  const x = clamp(n);
  return x * x * (3 - 2 * x);
}
function fitCurrent(el) {
  const width = el.clientWidth,
    height = el.clientHeight;
  const dpr = Math.min(2, devicePixelRatio, 2140 / Math.max(1, width));
  el.width = Math.round(width * dpr);
  el.height = Math.round(height * dpr);
  el.getContext('2d').setTransform(dpr, 0, 0, dpr, 0, 0);
}
const resizeLight = new ResizeObserver((entries) => {
  for (const entry of entries) fitCurrent(entry.target);
});
resizeLight.observe(valley);
resizeLight.observe(outro);
function drawCurrent(el, time) {
  const width = el.clientWidth,
    height = el.clientHeight;
  if (!width || !height) return;
  const c = el.getContext('2d');
  const end = el === outro;
  const small = compact.matches;
  const pi = Math.PI;
  const t = time * (end ? 0.74 : 1);
  const power = end ? 0 : energy;
  const lift = end ? 0 : drift;
  const amount = 0.9 + power * 0.45;
  const steps = Math.ceil(width / 8);
  const lines = small ? 18 : 26;
  c.clearRect(0, 0, width, height);
  c.globalCompositeOperation = 'lighter';
  const ink = c.createLinearGradient(0, 0, width, 0);
  const stops =
    small || end
      ? [
          [0, 0.74],
          [0.32, 0.94],
          [0.7, 0.68],
          [1, 0.91],
        ]
      : [
          [0, 0.36],
          [0.15, 0.15],
          [0.28, 0.28],
          [0.42, 0.82],
          [0.56, 1],
          [0.86, 0.98],
          [1, 0.48],
        ];
  for (const [x, a] of stops) ink.addColorStop(x, 'rgba(226,236,255,' + a + ')');
  c.strokeStyle = ink;
  // Sample the spine only once per frame. Nearby strands share its motion,
  // separating at the crests and crossing at nodes like a plucked string.
  const path = [];
  for (let i = 0; i <= steps; i++) {
    const x = i / steps;
    const swell = Math.sin(13 * x - t * 1.15);
    const fold = Math.cos(17 * x - t * 0.93);
    const open = Math.sin(8.4 * x + t * 0.68);
    const free = end || small ? 1 : 0.3 + 0.7 * smooth((x - 0.3) * 7);
    const level = end ? 0.52 : small ? 0.53 : 0.82 - 0.31 * smooth((x - 0.29) * 3.7) - 0.1 * x;
    const y = level + free * (0.11 * swell + 0.065 * Math.cos(6 * x + t * 0.82) + lift * 0.065);
    path.push([
      x * width,
      y * height,
      (open * 0.12 + fold * 0.07) * height * free * amount,
      0.079 * height * free * amount,
      8 * x - t,
    ]);
  }
  function strand(q) {
    c.beginPath();
    for (let i = 0; i < path.length; i++) {
      const p = path[i];
      const y = p[1] + q * p[2] + p[3] * Math.sin(p[4] + q * 2.9);
      c.lineTo(p[0], y);
    }
  }
  for (let i = 0; i < lines; i++) {
    const q = (2 * i) / (lines - 1) - 1;
    strand(q);
    c.lineWidth = i % 8 === 0 ? 1.04 : 0.67;
    c.globalAlpha = (0.115 + 0.18 * (1 - q * q)) * (1 + power * 0.28);
    c.stroke();
    if (i % 5 === 0) {
      c.globalAlpha = 0.024;
      c.lineWidth = 10;
      c.stroke();
    }
  }
  // A single, tapering highlight moves along the central strand.
  if (!end) {
    const head = ((time * 0.175) % 1) * 1.42 - 0.13;
    const shine = c.createLinearGradient((head - 0.19) * width, 0, (head + 0.012) * width, 0);
    shine.addColorStop(0, '#b2c9ff00');
    shine.addColorStop(0.72, '#eef3ff5c');
    shine.addColorStop(0.94, '#fff');
    shine.addColorStop(1, '#ffffff00');
    c.strokeStyle = shine;
    strand(0.13);
    c.globalAlpha = 0.16 + 0.77 * smooth((head - 0.3) * 5);
    c.lineWidth = 1.28;
    c.stroke();
    c.globalAlpha *= 0.16;
    c.lineWidth = 6;
    c.stroke();
  }
  // Glints pass through the same strands; deterministic phases avoid flicker.
  c.fillStyle = '#edf3ff';
  const count = Math.min(158, Math.floor(width / 7));
  for (let i = 1; i <= count; i++) {
    const x = (i * 0.618034 + t * (0.033 + 0.009 * (i % 5))) % 1;
    const u = x * steps,
      j = Math.floor(u),
      part = u - j;
    const a = path[j],
      b = path[j + 1];
    const q = Math.cos(i * 1.12);
    const spread = (i % 6 === 0 ? 0.42 : 0.055) * Math.sin(i * 4.68 + t * 0.42);
    const y =
      (a[1] + q * a[2]) * (1 - part) +
      (b[1] + q * b[2]) * part +
      a[3] * Math.sin(8 * x - t + q * 2.9) +
      height * spread;
    const r = 0.46 + (i % 9) * 0.093;
    const fade = Math.sin(t * 1.22 + 3 * i) ** 2 * Math.sin(pi * clamp(y / height));
    c.globalAlpha = fade * (small || end ? 0.8 : 0.24 + 0.62 * clamp((x - 0.26) * 5));
    c.beginPath();
    c.arc(x * width, y, r, 0, pi * 2);
    c.fill();
    if (i % 4 === 0) {
      c.globalAlpha *= 0.13;
      c.beginPath();
      c.arc(x * width, y, 3 * r, 0, pi * 2);
      c.fill();
    }
  }
  c.globalAlpha = 1;
}
function animateCurrent(now) {
  currentFrame = requestAnimationFrame(animateCurrent);
  const dt = now - lastTime;
  if (dt < 32) return;
  lastTime = now;
  tick += Math.min(dt, 65) * 0.001;
  drift += (pointerY - drift) * 0.085;
  if (onscreen) {
    advanceLyric(Math.min(dt, 65) * 0.001);
    drawCurrent(valley, tick);
  }
  if (endVisible) drawCurrent(outro, tick);
}
function syncCurrent() {
  const run = (onscreen || endVisible) && !motionOff() && !suspended();
  if (run && !currentFrame) {
    lastTime = performance.now();
    currentFrame = requestAnimationFrame(animateCurrent);
  } else if (!run && currentFrame) {
    cancelAnimationFrame(currentFrame);
    currentFrame = 0;
  }
}
new IntersectionObserver(([entry]) => {
  endVisible = entry.isIntersecting;
  syncCurrent();
}).observe(outro);
const deck = one('.deck');
function aim(x, y) {
  pointerY = y;
  deck.style.setProperty('--sweep', x * 25 - y * 12 + 'deg');
  deck.style.setProperty('--deck-x', x * 9 + 'px');
  deck.style.setProperty('--deck-y', y * 6 + 'px');
}
hero.addEventListener('pointermove', (e) => {
  if (e.pointerType !== 'mouse' || motionOff() || compact.matches) return;
  aim((e.clientX / innerWidth) * 2 - 1, (e.clientY / innerHeight) * 2 - 1);
});
hero.addEventListener('pointerleave', () => aim(0, 0));
compact.addEventListener('change', () => aim(0, 0));

// Use natural scrolling. Only the stable frame stays pinned while the two
// library chapters pass. Small heights and reduced motion retain a manual gallery.
const header = one('header');
const playhead = one('.reading i');
const tour = one('#library');
const stage = one('.showcase');
const frameBox = one('.tour-frame');
const shot = one('#library .mac');
const links = all('nav a[href^="#"]');
const chaptersByLink = [
  [hero, '#overview'],
  [one('#features'), '#features'],
  [one('#visual'), '#visual'],
  [one('#sound'), '#sound'],
  [one('#everyday'), '#everyday'],
  [one('#faq'), '#faq'],
].map(([section, hash]) => ({ section, link: links.find((a) => a.hash === hash) }));
const guidedSize = matchMedia(
  '(min-width:951px) and (min-height:670px) and (orientation:landscape), (min-width:761px) and (max-width:950px) and (min-height:690px) and (orientation:landscape), (max-width:600px) and (min-height:754px), (min-width:601px) and (max-width:1000px) and (orientation:portrait) and (min-height:910px)',
);
let scrollFrame = 0;
let activeLink = links[0];
let scrollChapter = -1;
function fitTour() {
  const guided = !motionOff() && guidedSize.matches;
  if (guided !== tour.classList.contains('guided')) {
    const before = stage.getBoundingClientRect();
    const retain = before.bottom < innerHeight * 0.5;
    tour.classList.toggle('guided', guided);
    scrollChapter = -1;
    // Keep a reader who changed motion preference further down on their section.
    if (retain)
      window.scrollBy({ top: stage.getBoundingClientRect().bottom - before.bottom, behavior: 'instant' });
  }
  scheduleWindow();
}
function tourTravel(region) {
  return tour.classList.contains('guided') ? region.height - frameBox.getBoundingClientRect().height : 0;
}
function openChapter(next) {
  const i = screens.findIndex((tab) => tab.dataset.screen === next);
  const region = stage.getBoundingClientRect();
  const travel = tourTravel(region);
  if (travel > 0) {
    // Both positions show exactly the same pinned surface. Align its
    // scroll cursor without playing the intervening chapters on a direct pick.
    scrollChapter = i;
    window.scrollTo({
      top: scrollY + region.top + (travel * i) / (screens.length - 1),
      behavior: 'instant',
    });
  }
  selectChapter(i);
}
function frameWindow() {
  scrollFrame = 0;
  const height = innerHeight;
  const ratio = clamp(scrollY / Math.max(1, root.scrollHeight - height));
  const region = stage.getBoundingClientRect();
  const travel = tourTravel(region);
  const active = chaptersByLink.reduce(
    (current, { section, link }) => (section.getBoundingClientRect().top < height * 0.32 ? link : current),
    links[0],
  );
  const entering = smooth((region.top / height - 0.02) / 0.92);
  header.classList.toggle('pinned', scrollY > 36);
  playhead.style.transform = 'translate3d(' + ((ratio - 1) * 100).toFixed(4) + '%,0,0)';
  if (active !== activeLink) {
    activeLink.classList.remove('active');
    activeLink.removeAttribute('aria-current');
    activeLink = active;
    activeLink.classList.add('active');
    activeLink.setAttribute('aria-current', 'location');
  }
  scrollArt();
  if (region.bottom < 0 || region.top > height) return;
  if (travel > 0 && !motionOff()) {
    const progress = clamp(-region.top / travel);
    const position = progress * (screens.length - 1);
    const next = Math.round(position);
    // A few pixels of travel make slow trackpad scrolls visible between cuts.
    // Keep exact resting positions when a chapter is picked directly.
    const drift = Math.abs(Math.sin(position * Math.PI));
    shot.parentElement.style.setProperty('--zoom', (1 + drift * 0.017).toFixed(4));
    if (scrollChapter !== next) {
      scrollChapter = next;
      selectChapter(next);
    }
  }
  shot.style.transform =
    entering && !motionOff()
      ? 'perspective(1500px) translateY(' +
        entering * 40 +
        'px) rotateX(' +
        entering * 11 +
        'deg) scale(' +
        (1 - entering * 0.1) +
        ')'
      : '';
}
function scheduleWindow() {
  if (!scrollFrame) scrollFrame = requestAnimationFrame(frameWindow);
}
window.addEventListener('resize', scheduleWindow);
window.addEventListener('scroll', scheduleWindow, { passive: true });
guidedSize.addEventListener('change', fitTour);
new ResizeObserver(scheduleWindow).observe(document.body);
fitTour();

// Browsing changes only the selection. Press the center cover to listen.
const rack = one('.sleeves');
const covers = all('[data-mood]');
const moods = all('.mood-picker p');
let mood = 2;
function chooseMood(target) {
  const count = covers.length;
  mood = (target + count) % count;
  covers.forEach((card, i) => {
    const offset = ((i - mood + count + 2) % count) - 2;
    const d = Math.abs(offset);
    const sign = Math.sign(offset);
    card.tabIndex = d === 0 ? 0 : -1;
    card.setAttribute('aria-pressed', String(d === 0));
    card.style.setProperty('--layer', 3 - d);
    card.style.setProperty('--slide', sign * [0, 79, 144][d] + '%');
    card.style.setProperty('--lift', [0, 5, 9][d] + '%');
    card.style.setProperty('--turn', sign * [0, -16, -22][d] + 'deg');
    card.style.setProperty('--tilt', offset * 2.5 + 'deg');
    card.style.setProperty('--scale', [1, 0.87, 0.74][d]);
    card.style.setProperty('--shade', [1, 0.75, 0.49][d]);
    card.style.setProperty('--color', [1, 0.63, 0.32][d]);
    moods[i].hidden = d !== 0;
  });
  moodState();
  rack.style.setProperty(
    '--sleeve-tint',
    ['89 169 192', '115 160 146', '194 122 74', '215 178 104', '94 109 195'][mood],
  );
  if (!motionOff())
    reveal(moods[mood], { opacity: [0, 1], transform: ['translateY(6px)', 'translateY(0)'] }, 390);
}
for (const [i, card] of covers.entries())
  card.onclick = () => {
    card.focus({ preventScroll: true });
    if (i !== mood) chooseMood(i);
    else listenMood(i);
  };
one('.mood-prev').onclick = () => chooseMood(mood - 1);
one('.mood-next').onclick = () => chooseMood(mood + 1);
rack.addEventListener('keydown', (e) => {
  if (!['ArrowRight', 'ArrowLeft'].includes(e.key)) return;
  e.preventDefault();
  chooseMood(mood + (e.key === 'ArrowRight' ? 1 : -1));
  covers[mood].focus({ preventScroll: true });
});
let touchStart;
rack.addEventListener(
  'touchstart',
  (e) => {
    touchStart = e.touches.length === 1 ? e.touches[0] : null;
  },
  { passive: true },
);
rack.addEventListener(
  'touchend',
  (e) => {
    if (!touchStart) return;
    const dx = e.changedTouches[0].clientX - touchStart.clientX;
    const dy = e.changedTouches[0].clientY - touchStart.clientY;
    touchStart = null;
    if (Math.abs(dx) > 35 && Math.abs(dx) > Math.abs(dy) * 1.4) {
      if (e.cancelable) e.preventDefault();
      chooseMood(mood + (dx < 0 ? 1 : -1));
    }
  },
  { passive: false },
);

// Use the Mac app's center frequencies, preset gains and headroom. The curve
// shows those five gain values, not a measurement of the user's audio device.
const presets = all('.presets button');
const gains = [
  [0, 0, 0, 0, 0],
  [-2, 0, 3, 2, 0],
  [5, 2, 0, -1, 0],
  [-1, 0, 1, 3, 4],
];
const bandsHz = [80, 300, 1000, 3500, 10000];
const bandDots = bandsHz.map((h, i) => {
  const dot = document.createElement('i'),
    input = document.createElement('input');
  input.type = 'range';
  input.min = '-9';
  input.max = '9';
  input.step = '0.5';
  input.value = '0';
  input.setAttribute('aria-label', h + ' Hz');
  dot.append(input);
  one('.handles').append(dot);
  one('.dbs').append(document.createElement('output'));
  input.oninput = () => {
    cancelAnimationFrame(curveFrame);
    levels[i] = Number(input.value);
    custom();
    drawCurve();
  };
  return dot;
});
const dbs = all('.dbs output');
let comparing = false;
function custom() {
  levels = levels.map((g) => Math.round(g * 2) / 2);
  preset = gains.findIndex((row) => row.every((g, i) => levels[i] === g));
  highlightEQ();
  if (graph) applyPreset();
  else if (!audio.paused) prepareEQ();
}
function highlightEQ() {
  presets.forEach((el, n) => el.setAttribute('aria-pressed', String(n === preset)));
}
function targetEQ() {
  return comparing ? gains[0] : preset < 0 ? levels : gains[preset];
}

const curve = one('.band-curve'),
  fill = one('.band-area');
const eqFallback = one('.eq-fallback');
let preset = 0,
  graph,
  curveFrame = 0,
  levels = gains[0].slice();
eqFallback.hidden = location.protocol !== 'file:' && typeof AudioContext === 'function';
function drawCurve() {
  const y = (comparing ? gains[0] : levels).map((gain, i) => {
    const point = 80 - gain * 8;
    const db = Math.round(gain * 2) / 2;
    bandDots[i].firstChild.value = String(db);
    const v = (db > 0 ? '+' : '') + db + ' dB';
    if (dbs[i].textContent !== v) {
      dbs[i].textContent = v;
      bandDots[i].firstChild.setAttribute('aria-valuetext', v);
    }
    bandDots[i].style.setProperty('--band', ((-gain * 8) / 160) * 100 + '%');
    return point;
  });
  let line = 'M0 ' + y[0] + ' H50';
  for (let i = 1; i < y.length; i++) {
    line +=
      ' C' + i * 100 + ' ' + y[i - 1] + ' ' + i * 100 + ' ' + y[i] + ' ' + (i * 100 + 50) + ' ' + y[i];
  }
  line += ' H500';
  curve.setAttribute('d', line);
  fill.setAttribute('d', line + ' V160 H0Z');
}
function changeCurve() {
  cancelAnimationFrame(curveFrame);
  const start = performance.now(),
    initial = levels.slice();
  function step(now) {
    const t = motionOff() ? 1 : smooth((now - start) / 380);
    levels = initial.map((v, i) => v + (gains[preset][i] - v) * t);
    drawCurve();
    if (t < 1) curveFrame = requestAnimationFrame(step);
  }
  step(start);
}
function applyPreset() {
  if (!graph) return;
  const { context, filters, output } = graph;
  const now = context.currentTime;
  filters.forEach((filter, i) => filter.gain.setTargetAtTime(targetEQ()[i], now, 0.023));
  output.gain.setTargetAtTime(10 ** (-Math.max(0, ...targetEQ()) / 20), now, 0.023);
}
function prepareEQ() {
  if (!graph && !eqFallback.hidden) return;
  try {
    if (!graph) {
      const context = new AudioContext();
      const filters = bandsHz.map((frequency) => {
        const filter = context.createBiquadFilter();
        filter.type = 'peaking';
        filter.frequency.value = frequency;
        filter.Q.value = 0.92;
        return filter;
      });
      const output = context.createGain();
      filters.forEach((filter, i) => filter.connect(filters[i + 1] || output));
      const analyser = context.createAnalyser();
      analyser.fftSize = 2048;
      analyser.smoothingTimeConstant = 0.66;
      output.connect(analyser);
      analyser.connect(context.destination);
      context.createMediaElementSource(audio).connect(filters[0]);
      graph = { context, filters, output, analyser, bins: new Uint8Array(analyser.frequencyBinCount) };
      applyPreset();
    }
    graph.context.resume().catch(() => {
      eqFallback.hidden = false;
      compare.disabled = true;
    });
  } catch {
    eqFallback.hidden = false;
    compare.disabled = true;
  }
}
// When changing tracks playback may already have resumed by the time
// the previous track's pause event is delivered.
audio.addEventListener('pause', () => {
  if (audio.paused && graph) graph.context.suspend().catch(() => {});
});
for (const [i, button] of presets.entries())
  button.onclick = () => {
    preset = i;
    highlightEQ();
    changeCurve();
    if (graph) applyPreset();
    else if (!audio.paused) prepareEQ();
  };
drawCurve();
one('.reset').onclick = () => presets[0].click();
const compare = one('.compare');
function original(on) {
  if (comparing === on) return;
  comparing = on;
  compare.setAttribute('aria-pressed', String(on));
  compare.classList.toggle('held', on);
  drawCurve();
  if (graph) applyPreset();
}
compare.onpointerdown = (e) => {
  compare.setPointerCapture(e.pointerId);
  original(true);
};
compare.onpointerup =
  compare.onpointercancel =
  compare.onlostpointercapture =
  compare.onblur =
    () => original(false);
compare.onkeydown = (e) => {
  if (['Space', 'Enter'].includes(e.code)) {
    e.preventDefault();
    original(true);
  }
};
compare.onkeyup = () => original(false);
window.addEventListener('blur', compare.onblur);
let previewStarted = false,
  arriving = false;
const onstage = new Set();
function syncMini() {
  if (!audio.paused) previewStarted = true;
  mini.hidden = !outside || (!arriving && onstage.size > 0) || !previewStarted;
  if (mini.hidden) expandMini(false);
}
const fullTransport = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      if (entry.intersectionRatio >= 0.8) onstage.add(entry.target);
      else onstage.delete(entry.target);
    }
    studioOnScreen = onstage.has(one('.studio-top'));
    syncMini();
    updateLights();
  },
  { rootMargin: '-68px 0px -35px 0px', threshold: 0.8 },
);
for (const el of all('.studio-top,.artist .transport')) fullTransport.observe(el);

new IntersectionObserver(([entry]) => {
  entry.target.classList.toggle('in-view', entry.isIntersecting);
}).observe(one('.benefits'));

const entrances = new IntersectionObserver(
  (entries) => {
    for (const entry of entries)
      if (entry.isIntersecting) {
        entrances.unobserve(entry.target);
        if (!motionOff()) entry.target.classList.add('entered');
      }
  },
  { rootMargin: '0px 0px -4% 0px' },
);
for (const el of all(
  '.section-head, .sleeves, .sound-copy, .studio, .benefits article, .faq > div:first-child, .faq details, .lightweight, .listening-notes > div, .outro .copy',
))
  entrances.observe(el);
function motionLabel() {
  motion.hidden = reduceMotion.matches;
  const off = motionOff();
  label(motion, off ? '开启页面动效' : '关闭页面动效', off ? 'Enable motion' : 'Disable motion');
}
function updateMotion() {
  const off = motionOff();
  root.classList.toggle('suspended', suspended());
  if (off) {
    root.classList.remove('intro');
    for (const el of all('.entered')) el.classList.remove('entered');
    mark.classList.remove('writing');
    showMoment(period(), false);
    for (const transition of transitions.values()) transition.cancel();

    aim(0, 0);
  }
  motionLabel();
  if (onscreen) updatePosition();
  updateLights();
  syncCurrent();
  syncScene();
  fitTour();
}
motion.onclick = () => {
  const off = root.classList.toggle('still');
  try {
    localStorage.setItem('miyuvo.motion', off ? 'off' : 'on');
  } catch {}
  updateMotion();
};
document.addEventListener('visibilitychange', updateMotion);
reduceMotion.addEventListener('change', updateMotion);

// A single transport for the album, listening room, navigation and coda.
const choose = (zh, en) => (english ? en : zh);
const progressKnob = one('#mini-more input');
const detailsButton = one('.mini-open');
function expandMini(open) {
  one('#mini-more').hidden = !open;
  detailsButton.setAttribute('aria-expanded', String(open));
  label(detailsButton, open ? '收起试听' : '展开试听', open ? 'Collapse player' : 'Expand player');
}
detailsButton.onclick = () => {
  menuOpen(false);
  expandMini(one('#mini-more').hidden);
};
progressKnob.oninput = () => jump(Number(progressKnob.value));
for (const e of ['pointerdown', 'focusin'])
  document.addEventListener(e, (ev) => {
    if (!mini.contains(ev.target) && !one('#mini-more').hidden) expandMini(false);
  });
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && !one('#mini-more').hidden) {
    expandMini(false);
    detailsButton.focus();
  }
});
const roller = one('.poem-roll');
const poems = [
  [
    '清晨的风穿过山谷',
    '雾落在松枝之间',
    '沿着银白的山脊',
    '第一束光落在肩头',
    '回声在远处停留',
    '湖面轻轻晃动',
    '小路没入云端',
    '给早晨留一段空白',
  ],
  [
    '晨光铺满海面',
    '潮水掠过脚尖',
    '风帆在天边转弯',
    '听一听浪花的节拍',
    '蓝色留在眼睛里',
    '海鸟飞向更远处',
    '一行脚印被抚平',
    '让下一阵风带路',
  ],
  [
    '深夜关掉一盏灯',
    '星轨在窗前舒展',
    '远处的街道睡去',
    '月亮绕行半圈',
    '时间在指尖停留',
    '光穿过长夜',
    '你看那一颗星',
    '又回到了原点',
  ],
  [
    '午后慢了半拍',
    '咖啡留下一圈光',
    '窗边坐着一只猫',
    '唱针走过细纹',
    '两三声轻轻的笑',
    '消息留到明天',
    '最后一口余温',
    '留给落日以前',
  ],
  [
    '推开一页薄雾',
    '纸上有一片海',
    '文字在风里起伏',
    '读到你停下的地方',
    '光影轻轻翻页',
    '一段留白渐渐铺开',
    '书签记住这一行',
    '故事还在继续',
  ],
];
const verses = [
  [
    'Morning crosses the valley',
    'Mist rests on the pines',
    'Over the silver ridge',
    'First light on my shoulder',
    'An echo in the distance',
    'Ripples on the lake',
    'A trail into the clouds',
    'A morning of my own',
  ],
  [
    'Light upon the sea',
    'Water at my heels',
    'A sail turns away',
    'Listen to the tide',
    'Blue in my eyes',
    'The gulls fly on',
    'One last footprint',
    'Follow the wind',
  ],
  [
    'One light goes out',
    'Stars trace an arc',
    'The streets fall asleep',
    'Half a silver moon',
    'Time in my hands',
    'A thread of light',
    'Look at that star',
    'Back where it began',
  ],
  [
    'Afternoon slows down',
    'A ring of coffee',
    'A cat by the window',
    'The needle glides',
    'A little laughter',
    'Tomorrow can wait',
    'A sip of warmth',
    'Before the sun sets',
  ],
  [
    'A page of mist',
    'A sea of paper',
    'Words in the wind',
    'Where you paused',
    'Light turns a page',
    'An open space',
    'A folded corner',
    'The story goes on',
  ],
];
let activeLine = -1,
  saved = null,
  returnTimer = 0;
function recenter() {
  clearTimeout(returnTimer);
  returnTimer = 0;
  const line = roller.children[activeLine];
  if (line)
    roller.scrollTo({
      top: line.offsetTop + (line.clientHeight - roller.clientHeight) / 2,
      behavior: motionOff() ? 'instant' : 'smooth',
    });
}
function browseLines() {
  if (!returnTimer) roller.scrollTo({ top: roller.scrollTop, behavior: 'instant' });
  clearTimeout(returnTimer);
  returnTimer = setTimeout(recenter, 2600);
}
for (const evt of ['wheel', 'touchmove', 'pointerdown', 'keydown'])
  roller.addEventListener(evt, browseLines, { passive: true });
roller.addEventListener(
  'scroll',
  () => {
    if (returnTimer) browseLines();
  },
  { passive: true },
);
function lineTime(i, track) {
  return (i * sessions[track].duration) / poems[track].length;
}
function refreshBookmark() {
  const match = saved && saved.track === index && saved.line === activeLine;
  one('.bookmark').setAttribute('aria-pressed', String(!!match));
  one('.bookmark span').textContent = match ? choose('已收藏', 'Saved') : choose('收藏这一句', 'Save line');
  one('.saved-line span').textContent = saved
    ? choose('重听 · ', 'Replay · ') + lineText(saved.track, saved.line)
    : choose('到沉浸播放收藏一句 ↗', 'Save a line in Now Playing ↗');
  one('.saved-line svg').style.display = saved ? '' : 'none';
}
function lineText(track, n) {
  return (english ? verses : poems)[track][n];
}
one('.bookmark').onclick = () => {
  saved =
    saved && saved.track === index && saved.line === activeLine ? null : { track: index, line: activeLine };
  refreshBookmark();
};
one('.saved-line').onclick = () => {
  if (!saved) {
    one('#features').scrollIntoView();
    return;
  }
  if (index !== saved.track) switchTrack(saved.track - index, false);
  jump(lineTime(saved.line, saved.track));
  play();
};
function progressUI(time) {
  const ratio = clamp(time / Number(seek.max));
  mini.style.setProperty('--elapsed', ratio * 360 + 'deg');
  one('.clockline i').style.transform = 'scaleX(' + ratio + ')';
  one('.wavelet').style.setProperty('--played', ratio * 100 + '%');
  progressKnob.value = String(time);
  progressKnob.setAttribute('aria-valuetext', clock(time) + ' / ' + clock(Number(seek.max)));
  const count = poems[index].length;
  const n = Math.min(count - 1, Math.floor(count * ratio + 0.0001));
  if (n !== activeLine) {
    activeLine = n;
    Array.from(roller.children).forEach((b, i) => b.setAttribute('aria-current', String(i === n)));
    if (!returnTimer && room.classList.contains('visible')) recenter();
    refreshBookmark();
  }
}
function refreshTrack() {
  const track = sessions[index];
  root.style.setProperty('--album', 'url("assets/' + track.id + '.webp")');
  one('.songname').textContent = one('.trackTitle').textContent = track.title;
  one('.series span').textContent = 'NO. 0' + (index + 1) + '　 /　 0' + clock(track.duration);
  one('.record').classList.toggle('night', ['orbit', 'amber'].includes(track.id));
  one('.replay small').textContent = clock(track.duration);
  progressKnob.max = String(track.duration);
  const bars = document.createDocumentFragment();
  track.wave.forEach((a, i) => {
    if (i % 2) return;
    const bar = document.createElement('b');
    bar.style.height = Math.max(2, a * 0.22) + 'px';
    bars.append(bar);
  });
  one('.wavelet').replaceChildren(bars);
  roller.replaceChildren();
  poems[index].forEach((_, i) => {
    const line = document.createElement('button');
    line.textContent = lineText(index, i);
    line.onclick = () => {
      jump(lineTime(i, index));
      recenter();
      if (audio.paused) play();
    };
    roller.append(line);
  });
  activeLine = -1;
  clearTimeout(returnTimer);
  returnTimer = 0;
  progressUI(pendingSeek ?? audio.currentTime);
}
new ResizeObserver(recenter).observe(roller);
function syncPlayback(on) {
  root.classList.toggle('spinning', on);
  moodState();
  one('.replay span').textContent = on
    ? choose('暂停', 'Pause')
    : audio.ended
      ? choose('再听一次', 'Replay')
      : audio.currentTime
        ? choose('继续听', 'Resume')
        : choose('试听', 'Listen');
  syncScene();
}
const byMood = [1, 0, 3, 4, 2];
function moodState() {
  covers.forEach((el, i) => {
    const name = moods[i].querySelector('strong').textContent;
    const on = !audio.paused && byMood[i] === index;
    el.querySelector('use').setAttribute('href', on ? '#pause' : '#play');
    el.setAttribute(
      'aria-label',
      name + (i === mood ? (on ? choose('，暂停', ' · Pause') : choose('，试听', ' · Listen')) : ''),
    );
  });
}
function listenMood(i) {
  if (byMood[i] !== index) switchTrack(byMood[i] - index, true);
  else if (audio.paused) play();
  else audio.pause();
}
covers.forEach((card) => {
  card.insertAdjacentHTML('beforeend', '<span><svg><use href="#play"/></svg></span>');
  card.onpointermove = (e) => {
    if (e.pointerType !== 'mouse' || motionOff() || card.getAttribute('aria-pressed') !== 'true') return;
    const r = card.getBoundingClientRect();
    card.style.setProperty('--pitch', ((e.clientY - r.top) / r.height - 0.5) * -9 + 'deg');
    card.style.setProperty('--yaw', ((e.clientX - r.left) / r.width - 0.5) * 9 + 'deg');
  };
  card.onpointerleave = () => {
    card.style.removeProperty('--pitch');
    card.style.removeProperty('--yaw');
  };
});
// Example library mirrors the Mac fixture. Its durations are not the short web previews.
const librarySongs = [
  ['mist', '雾里', 'In the Mist', '南屿', 'Nanyu', 216],
  ['jazz', 'A Little Blue', 'A Little Blue', 'The Noras', 'The Noras', 259],
  ['pool', 'Morning Light', 'Morning Light', 'Miyuvo', 'Miyuvo', 250],
  ['moon', '月亮与潮汐', 'Moon & Tide', '林溪', 'Lin Xi', 301],
  ['piano', 'Interlude', 'Interlude', 'Noah Ellis', 'Noah Ellis', 134],
  ['pool', '日落之前', 'Before Sunset', '岛屿来信', 'Island Post', 233],
];
function row(n, i) {
  const [art, zh, en, a, b, seconds] = librarySongs[n];
  const el = document.createElement('div');
  el.className = 'song-row';
  el.style.setProperty('--order', i);
  const cover = new Image();
  cover.alt = '';
  cover.src = 'assets/scene-' + art + '.webp';
  el.append(cover);
  for (const s of [choose(zh, en), choose(a, b), clock(seconds)]) {
    const node = document.createElement('span');
    node.textContent = s;
    el.append(node);
  }
  return el;
}
let minimum = 4,
  day = 3;
function renderRule() {
  const matches = librarySongs.map((_, i) => i).filter((i) => librarySongs[i][5] >= minimum * 60);
  one('.less').disabled = minimum === 2;
  one('.more-time').disabled = minimum === 5;
  one('.rule output').textContent = minimum + choose(' 分钟', ' min');
  one('.rule small').textContent = choose(
    '匹配 ' + matches.length + ' 首',
    matches.length + (matches.length === 1 ? ' match' : ' matches'),
  );
  one('.matches').replaceChildren(...matches.map(row));
  one('.matches').scrollTop = 0;
}
one('.less').onclick = () => {
  minimum--;
  renderRule();
};
one('.more-time').onclick = () => {
  minimum++;
  renderRule();
};
const diaries = [
  [4, 3, 0],
  [5, 1, 2],
  [2, 3, 1],
  [0, 2, 4],
  [1, 0, 5],
  [2, 4, 1],
  [3, 2, 5],
];
function chooseDay(i) {
  day = i;
  all('.calendar button').forEach((b, j) => b.setAttribute('aria-pressed', String(j === i)));
  one('.memories').replaceChildren(...diaries[i].map(row));
}
diaries.forEach((_, i) => {
  const b = document.createElement('button');
  b.textContent = String(i + 14);
  b.onclick = () => chooseDay(i);
  one('.calendar').append(b);
});
let libraryStart;
one('.tour-window').addEventListener(
  'touchstart',
  (e) => {
    libraryStart = e.touches.length === 1 ? e.touches[0] : null;
  },
  { passive: true },
);
one('.tour-window').addEventListener(
  'touchend',
  (e) => {
    if (!libraryStart) return;
    const dx = e.changedTouches[0].clientX - libraryStart.clientX,
      dy = e.changedTouches[0].clientY - libraryStart.clientY;
    libraryStart = null;
    if (Math.abs(dx) > 45 && Math.abs(dx) > Math.abs(dy) * 1.4) {
      if (e.cancelable) e.preventDefault();
      openChapter(dx < 0 ? 'journal' : 'tracks');
    }
  },
  { passive: false },
);

// A reversible match cut, driven only by scroll. No wheel interception.
const flight = one('#flight'),
  target = one('.record-target'),
  room = one('#features'),
  pressing = one('.pressing');
const transport = one('.player');
one('.skip').onclick = (e) => {
  e.preventDefault();
  scrollTo({
    top: Math.min(
      hero.offsetHeight * 0.22,
      Math.max(0, scrollY + transport.getBoundingClientRect().bottom - innerHeight + 32),
    ),
    behavior: 'instant',
  });
  one('.play').focus({ preventScroll: true });
};
flight.innerHTML = target.innerHTML;
// The grooves stay still while the label rotates. Match the phase across both handoffs.
function matchSpin(el) {
  if (motionOff()) return;
  for (const a of el.getAnimations())
    if (a.animationName === 'revolve') a.currentTime = audio.currentTime * 1000;
}
const strands = Array.from({ length: 19 }, (_, i) => {
  const d = i - 9;
  const opacity = 0.07 + 0.28 * (1 - Math.abs(d / 9)) ** 3;
  return `<path d="M0 ${283 + d * 5} C220 ${30 + d * 11} 420 ${460 - d * 10} 690 203 S1100 ${380 + d * 12} 1440 ${92 + d * 8}" opacity="${opacity}"/>`;
});
flight.insertAdjacentHTML(
  'afterbegin',
  '<svg viewBox="0 0 1440 420" preserveAspectRatio="none">' + strands.join('') + '</svg>',
);
function scrollArt() {
  const interval = hero.getBoundingClientRect();
  const endBox = pressing.getBoundingClientRect();
  const t = clamp(-interval.top / Math.max(1, interval.height));
  const canFly = !motionOff() && interval.height <= innerHeight * 1.25;
  const travel = t > 0.035 && t < 0.999 && canFly;
  const away = (canFly && t > 0.39) || transport.getBoundingClientRect().bottom <= header.offsetHeight;
  const crossing = travel && t < (compact.matches ? 0.89 : 0.71);
  if (away !== outside || crossing !== arriving) {
    outside = away;
    arriving = crossing;
    syncMini();
  }
  if (!travel) {
    if (!flight.hidden) {
      flight.hidden = true;
      root.classList.remove('flying', 'departed');
      hero.style.removeProperty('--exit');
      room.style.removeProperty('--arrival');
      matchSpin(t <= 0.035 ? one('.turn') : target.querySelector('i'));
    }
  } else {
    const start = deck.getBoundingClientRect(),
      finish = target.getBoundingClientRect(),
      a = smooth(t);
    const side = start.width + (finish.width - start.width) * a;
    const x = start.left + (finish.left - start.left) * a;
    const lift = Math.sin(Math.PI * t);
    const y =
      start.top + (finish.top - start.top) * a + lift * innerHeight * (compact.matches ? 0.09 : 0.024);
    flight.style.width = side + 'px';
    flight.style.transform = 'translate3d(' + x + 'px,' + y + 'px,0)';
    flight.style.setProperty('--wake', lift ** 2);
    flight.style.setProperty('--bend', (t - 0.5) * -16 + 'deg');
    hero.style.setProperty('--exit', 1 - smooth((t - 0.08) / 0.44));
    room.style.setProperty(
      '--arrival',
      compact.matches ? smooth((t - 0.73) / 0.23) : smooth((t - 0.29) / 0.55),
    );
    root.classList.toggle('departed', t > 0.46);
    if (flight.hidden) {
      flight.hidden = false;
      root.classList.add('flying');
      matchSpin(flight.querySelector('i'));
      updatePosition();
    }
  }
  if (endBox.top < innerHeight && endBox.bottom > 0) {
    const insert = motionOff() ? 1 : smooth((innerHeight - endBox.top) / (innerHeight * 0.64));
    pressing.style.setProperty('--slide-in', 1 - insert);
  }
}
// The original desktop screenshots stay available independently of the interactive demos.
const viewer = one('.zoom-surface'),
  photo = one('#zoom img'),
  zoomActions = all('.zoom-actions button');
let magnification = 1,
  panX = 0,
  panY = 0;
const pointers = new Map();
function positionImage() {
  const limitX = Math.max(0, (photo.clientWidth * magnification - viewer.clientWidth) / 2);
  const limitY = Math.max(0, (photo.clientHeight * magnification - viewer.clientHeight) / 2);
  panX = Math.max(-limitX, Math.min(limitX, panX));
  panY = Math.max(-limitY, Math.min(limitY, panY));
  photo.style.transform = 'translate(' + panX + 'px,' + panY + 'px) scale(' + magnification + ')';
  zoomActions[1].textContent = Math.round(magnification * 100) + '%';
  zoomActions[0].disabled = magnification <= 1;
  zoomActions[2].disabled = magnification >= 6;
}
function changeZoom(value, dx = 0, dy = 0) {
  const next = Math.max(1, Math.min(6, value)),
    ratio = next / magnification;
  panX = dx + (panX - dx) * ratio;
  panY = dy + (panY - dy) * ratio;
  magnification = next;
  positionImage();
}
function resetZoom() {
  pointers.clear();
  panX = panY = 0;
  // Open on the first useful detail instead of the mostly empty middle columns.
  if (viewer.clientWidth < 660) {
    magnification = Math.min(4, Math.max(2, 1120 / viewer.clientWidth));
    const focus = { tracks: [0.326, 0.246], journal: [0.332, 0.37], listening: [0.712, 0.51] }[
      photo.dataset.preview
    ];
    panX = (0.5 - focus[0]) * photo.clientWidth * magnification;
    panY = (0.5 - focus[1]) * photo.clientHeight * magnification;
  } else magnification = 1;
  positionImage();
}
zoomActions[0].onclick = () => changeZoom(magnification / 1.5);
zoomActions[1].onclick = () => changeZoom(1);
zoomActions[2].onclick = () => changeZoom(magnification * 1.5);
viewer.ondblclick = () => changeZoom(magnification > 1 ? 1 : 2.5);
viewer.onpointerdown = (e) => {
  viewer.setPointerCapture(e.pointerId);
  pointers.set(e.pointerId, e);
};
viewer.onpointermove = (e) => {
  const prior = pointers.get(e.pointerId);
  if (!prior) return;
  pointers.set(e.pointerId, e);
  const peer = Array.from(pointers.values()).find((pt) => pt.pointerId !== e.pointerId);
  if (peer) {
    const rect = viewer.getBoundingClientRect();
    const dist = (pt) => Math.hypot(peer.clientX - pt.clientX, peer.clientY - pt.clientY);
    changeZoom(
      (magnification * dist(e)) / Math.max(1, dist(prior)),
      (peer.clientX + prior.clientX - rect.width) / 2 - rect.left,
      (peer.clientY + prior.clientY - rect.height) / 2 - rect.top,
    );
  }
  panX += (e.clientX - prior.clientX) / (peer ? 2 : 1);
  panY += (e.clientY - prior.clientY) / (peer ? 2 : 1);
  positionImage();
};
viewer.onlostpointercapture =
  viewer.onpointerup =
  viewer.onpointercancel =
    (e) => pointers.delete(e.pointerId);
one('#zoom').onkeydown = (e) => {
  if (e.key === '+' || e.key === '=') zoomActions[2].click();
  if (e.key === '-') zoomActions[0].click();
  if (e.key.startsWith('Arrow')) {
    e.preventDefault();
    panX += e.key === 'ArrowLeft' ? 80 : e.key === 'ArrowRight' ? -80 : 0;
    panY += e.key === 'ArrowUp' ? 80 : e.key === 'ArrowDown' ? -80 : 0;
    positionImage();
  }
};
new ResizeObserver(() => {
  if (one('#zoom').open) positionImage();
}).observe(viewer);

// Share the release page, never the loopback preview, an authenticated URL or a file path.
const releaseURL = 'https://github.com/Doithoo/Miyuvo/releases/tag/v4.7.4';
const shareMessage = one('.copy-status');
one('.link-copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText(releaseURL);
    shareMessage.textContent = choose('已复制 GitHub 发行页链接。', 'GitHub release link copied.');
  } catch {
    const entry = one('.manual-link');
    entry.hidden = false;
    entry.value = releaseURL;
    entry.select();
    shareMessage.textContent = choose('请复制上方的发行页链接。', 'Copy the release link above.');
  }
};
one('.link-share').hidden = typeof navigator.share !== 'function';
one('.link-share').onclick = async () => {
  try {
    await navigator.share({
      title: 'Miyuvo 4.7.4',
      text: choose(
        'Miyuvo 觅悠 · 免费开源的 Mac 原生音乐播放器',
        'Miyuvo · Free, open-source music player for Mac',
      ),
      url: releaseURL,
    });
  } catch (e) {
    if (e.name !== 'AbortError') one('.link-copy').click();
  }
};
const theatre = one('.theatre');
const scene = createScene(theatre);

function syncScene() {
  scene.update(sceneOnScreen && !suspended(), !audio.paused && !motionOff(), motionOff());
}
new IntersectionObserver(([entry]) => {
  sceneOnScreen = entry.isIntersecting;
  syncScene();
  updateLights();
}).observe(theatre);
function sceneCaption() {
  const descriptions = {
    water: ['低音落下，水面泛起涟漪。', 'Watch the bass ripple across the water.'],
    columns: ['听一束光，随节拍升起。', 'Light rises with the beat.'],
    strings: ['每一次起伏，都来自此刻的旋律。', 'Fine strings trace the melody.'],
    simple: ['只留下唱片，和你。', 'Just you and the record.'],
  };
  one('.v-caption').textContent = choose(...descriptions[theatre.dataset.mode]);
}
for (const b of all('.modes button'))
  b.onclick = () => {
    theatre.dataset.mode = b.dataset.mode;
    for (const c of all('.modes button')) c.setAttribute('aria-pressed', String(c === b));
    sceneCaption();
    syncScene();
  };
function refreshLanguage() {
  refreshTrack();
  renderRule();
  chooseDay(day);
  sceneCaption();
  moodState();
  expandMini(false);
  compare.disabled = !eqFallback.hidden;
}
for (const el of all('.listening,.theatre,.outro,.tour-window')) {
  new IntersectionObserver(([entry]) => {
    el.classList.toggle('visible', entry.isIntersecting);
    if (el === room && entry.isIntersecting) {
      updatePosition();
      if (!returnTimer) recenter();
    }
    if (entry.isIntersecting) for (const label of el.querySelectorAll('.wax i,.vinyl i')) matchSpin(label);
  }).observe(el);
}
one('.tour-window').addEventListener('keydown', (e) => {
  if (e.target.closest('.calendar') && ['ArrowLeft', 'ArrowRight'].includes(e.key)) {
    chooseDay((day + (e.key === 'ArrowLeft' ? 6 : 1)) % 7);
    all('.calendar button')[day].focus({ preventScroll: true });
  }
});
if (!one('link[rel="canonical"]')) {
  try {
    english = localStorage.getItem('miyuvo.lang') === 'en';
  } catch {}
}
setupDownload();
chooseMood(mood);
translate();
sizeWave();
updateMotion();
