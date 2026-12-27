// Run with the verified loopback preview. Every browser context is disposable.
const { chromium, webkit } = require('playwright');
const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const engine = process.argv[2] === 'wk' ? webkit : chromium;
const label = engine.name();
const log = (...args) => console.log(label, ...args);
const base = 'http://127.0.0.1:4870/';
const errors = [];
function watch(p) {
  p.setDefaultTimeout(5500);
  p.on('pageerror', (e) => {
    errors.push(e.message);
    log(e.stack);
  });
  p.on('console', (e) => {
    if (e.type() === 'error') log(e.text());
  });
  p.on('request', (r) => {
    const u = new URL(r.url());
    if (u.protocol === 'https:' || (u.protocol === 'http:' && u.origin !== new URL(base).origin))
      errors.push(u.href);
  });
  p.on('response', (r) => {
    if (r.status() >= 400) errors.push(r.status() + ' ' + r.url());
  });
  return {
    click: (s) => p.locator(s).first().click(),
    check: async (fn, note) => assert(await p.evaluate(fn), note || String(fn)),
    go: async (s, y = 0) => {
      await p.evaluate(
        ([s, y]) =>
          scrollTo({
            top: scrollY + document.querySelector(s).getBoundingClientRect().top - y,
            behavior: 'instant',
          }),
        [s, y],
      );
      await p.waitForTimeout(380);
    },
    wait: (t) => p.waitForTimeout(t),
    until: (fn, arg) => p.waitForFunction(fn, arg),
    esc: async () => {
      await p.keyboard.press('Escape');
      await p.waitForFunction(() => !document.querySelector('dialog[open]'));
    },
  };
}
async function desktop(b) {
  const p = await b.newPage({ viewport: { width: 1440, height: 900 } });
  const { click, check, go, wait, until, esc } = watch(p);
  await p.goto(base);
  await wait(1600);
  await check(
    () =>
      !one('dialog[open]') && audio.paused && !graph && !spectra.size && root.scrollWidth === innerWidth,
  );
  await click('.nav-get');
  await wait(380);
  await check(
    () =>
      getComputedStyle(one('#download')).opacity === '1' &&
      one('.package').href.includes('4870/Miyuvo-4.7.5-arm64.dmg'),
  );
  await esc();
  await click('.play');
  await until(() => audio.currentTime > 0.24 && graph?.context.state === 'running' && spectra.get('mist'));
  await check(() => playButtons.every((b) => b.querySelector('use').getAttribute('href') === '#pause'));
  await go('.hero', -62);
  await check(() => getComputedStyle(one('.cta button')).pointerEvents !== 'none');
  await go('.hero', -472);
  await check(() => !mini.hidden && !flight.hidden);
  await go('#features');
  await until(() => mini.hidden && flight.hidden);
  await click('.poem-roll button:nth-child(2)');
  await until(() => activeLine === 1);
  await click('.bookmark');
  await check(() => saved.line === 1 && saved.track === 0);
  await wait(500);
  const y0 = await p.evaluate(() => roller.scrollTop);
  const mid = await p.locator('.poem-roll').boundingBox();
  await p.mouse.move(mid.x + mid.width * 0.5, mid.y + 100);
  await p.mouse.wheel(0, 130);
  await wait(440);
  assert((await p.evaluate(() => roller.scrollTop)) > y0 + 60, 'manual scroll');
  await wait(3140);
  await check(
    () =>
      Math.abs(
        roller.scrollTop -
          (roller.children[activeLine].offsetTop +
            (roller.children[activeLine].clientHeight - roller.clientHeight) / 2),
      ) < 3,
  );
  await click('.listening .scheme');
  await click('.listening .enlarge');
  await until(() => photo.naturalWidth && photo.src.endsWith('listening-light.webp') && one('#zoom').open);
  await p.keyboard.press('+');
  await check(() => magnification > 1);
  await esc();
  log('Web Audio, handoff, focus, bookmark, lyric recenter, light screenshot, zoom OK');
  await go('#discover', 68);
  await wait(750);
  await check(() => !mini.hidden && mood === 2 && index === 0);
  await click('.mini-open');
  await check(() => !one('#mini-more').hidden);
  await p.locator('#mini-more input').focus();
  await p.keyboard.press('ArrowRight');
  await p.keyboard.press('Escape');
  await check(() => one('#mini-more').hidden);
  await click('.mini-play');
  await until(() => audio.paused && graph.context.state === 'suspended');
  await click('.mood-next');
  await check(() => mood === 3 && index === 0 && audio.paused);
  for (const m of [3, 4, 0, 1, 2]) {
    if (m !== 3) await click('.mood-next');
    await wait(750);
    await click('.sleeves button[aria-pressed=true]');
    await until(
      (m) =>
        index === byMood[m] &&
        !audio.paused &&
        audio.currentTime > 0.19 &&
        Number.isFinite(audio.duration) &&
        graph.context.state === 'running',
      m,
    );
    await check(
      () =>
        one('.songname').textContent === one('.trackTitle').textContent &&
        one('.track strong').textContent === one('.mini strong').textContent,
    );
  }
  log('five records, browse, controls, mini-player and seek OK');
  await go('#library');
  await check(
    () => one('.matches').children.length === 3 && page === 'tracks' && tour.classList.contains('guided'),
  );
  await click('.more-time');
  await check(() => one('.matches').children.length === 1 && minimum === 5 && one('.more-time').disabled);
  for (let j = 0; j < 3; j++) await click('.less');
  await check(() => one('.matches').children.length === 6 && minimum === 2 && one('.less').disabled);
  await click('#library .scheme');
  await click('#library .enlarge');
  await until(() => photo.src.endsWith('tracks-dark.webp') && photo.naturalWidth === 1360);
  await esc();
  await click('[data-screen=journal]');
  await until(() => page === 'journal');
  await p.keyboard.press('Home');
  await until(() => page === 'tracks');
  await p.keyboard.press('End');
  await until(() => page === 'journal');
  // A real pointer press avoids the harness scrolling to a sticky child's unpinned coordinates.
  const tap = async (s) => {
    const r = await p.locator(s).boundingBox();
    await p.mouse.click(r.x + r.width / 2, r.y + r.height / 2);
  };
  await wait(650);
  await p.locator('.calendar button').first().focus();
  await p.keyboard.press('ArrowRight');
  await wait(300);
  await check(() => page === 'journal');
  await tap('.calendar button:nth-child(2)');
  await check(() => day === 1);
  await tap('.saved-line');
  await until(
    () =>
      index === 0 && activeLine === 1 && audio.currentTime >= 5 && audio.currentTime < 9 && !audio.paused,
  );
  await check(() => saved.track === index && one('.bookmark').getAttribute('aria-pressed') === 'true');
  await click('.lang');
  await check(
    () =>
      english &&
      day === 1 &&
      page === 'journal' &&
      saved.line === 1 &&
      one('.saved-line span').textContent.includes('Mist rests'),
  );
  await click('.lang');
  log('playlist filtering, journal, saved-line replay across tracks and language OK');
  await go('#visual', 68);
  await wait(650);
  await check(
    () =>
      sceneOnScreen &&
      !one('.theatre').classList.contains('fallback') &&
      one('.water').width > 0 &&
      one('nav .active').hash === '#visual',
  );
  for (const m of ['strings', 'columns', 'simple', 'water']) {
    await click('.modes button[data-mode=' + m + ']');
    await wait(230);
    await check(() => theatre.dataset.mode === one('.modes button[aria-pressed=true]').dataset.mode);
  }
  await click('.visual-play');
  await until(() => audio.paused);
  await until(
    () => !lights && playButtons.every((b) => b.querySelector('use').getAttribute('href') === '#play'),
  );
  await click('.visual-play');
  await go('#sound', 80);
  await wait(800);
  await check(() => !sceneOnScreen && mini.hidden && studioOnScreen && graph.filters.length === 5);
  for (const i of [3, 1, 0, 2]) {
    await click('.presets button:nth-child(' + (i + 1) + ')');
    await wait(495);
    await check(
      () =>
        graph.filters.every((f, j) => Math.abs(f.gain.value - gains[preset][j]) < 0.07) &&
        levels.every((v, j) => Math.abs(v - gains[preset][j]) < 0.001) &&
        Math.max(...graph.bins) > 2,
    );
  }
  const xy = await p.locator('.handles input').first().boundingBox();
  await p.mouse.move(xy.x + xy.width / 2, xy.y + xy.height * 0.24);
  await p.mouse.down();
  await p.mouse.move(xy.x + xy.width / 2, xy.y + xy.height * 0.69, { steps: 9 });
  await p.mouse.up();
  await check(() => preset === -1 && levels[0] < -2);
  await p.locator('.handles input').first().focus();
  await p.keyboard.press('ArrowUp');
  const g = await p.evaluate(() => levels[0]);
  const cmp = await p.locator('.compare').boundingBox();
  await p.mouse.move(cmp.x + 10, cmp.y + 14);
  await p.mouse.down();
  await wait(250);
  await check(
    () =>
      comparing &&
      graph.filters.every((f) => Math.abs(f.gain.value) < 0.05) &&
      dbs[0].textContent === '0 dB',
  );
  await p.mouse.up();
  await wait(220);
  await check(() => !comparing && Math.abs(graph.filters[0].gain.value - levels[0]) < 0.07);
  assert.equal(g, await p.evaluate(() => levels[0]));
  await click('.reset');
  await wait(440);
  await check(() => levels.every((x) => x === 0));
  log('four modes, analyser signal, presets, drag, keyboard, compare and reset OK');
  await go('#everyday', 68);
  await wait(1950);
  await click('.tray-play');
  await until(() => audio.paused);
  await click('.tray-track .sample-next');
  await check(() => one('.tray-track img').src === one('.label').src && audio.paused);
  await click('.catalog-link');
  await click('#catalog .notebook summary');
  await wait(480);
  await check(() => one('#catalog details[open] p').getBoundingClientRect().height > 0);
  await click('#catalog a[href="#features"]');
  await until(() => Math.abs(room.getBoundingClientRect().top) < 2 && !one('dialog[open]'));
  await go('#faq', 70);
  await click('#faq summary');
  await wait(450);
  await check(() => one('#faq details[open] p').getBoundingClientRect().height > 0);
  await go('#feedback', 78);
  await check(() => all('#feedback a').length === 4 &&
    all('#feedback a').every(a => a.target === '_blank' && a.relList.contains('noopener') && a.relList.contains('noreferrer')));
  await go('footer');
  await wait(400);
  await check(() => Math.abs(playhead.getBoundingClientRect().right - innerWidth) < 1);
  await click('.replay');
  await until(() => !audio.paused);
  await click('.mini-open');
  await click('.mini-stop');
  await check(() => audio.paused && mini.hidden);
  await click('footer [data-open=changes]');
  await click('#changes [data-open=download]');
  await check(() => one('#download').open);
  await esc();
  await click('footer [data-open=privacy]');
  await esc();
  await click('footer a[href="#feedback"]');
  await until(() => one('#feedback').getBoundingClientRect().top < 120 && one('#feedback').getBoundingClientRect().top > 0);
  await check(() => one('#feedback-title').getBoundingClientRect().top > header.getBoundingClientRect().bottom);
  log('menu bar demo, catalog links, FAQ, feedback, progress, coda, stacked dialogs OK');
  await p.close();
}
async function mobile(b) {
  const p = await b.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  const { click, check, go, until, wait, esc } = watch(p);
  await p.goto(base);
  await wait(1300);
  await click('.hamburger');
  await click('nav [data-open=download]');
  await check(() => one('#download').open && one('.link-copy').clientWidth > 100);
  await esc();
  await go('#features');
  await click('.listening .enlarge');
  await until(() => magnification > 2 && photo.naturalWidth > 0);
  const v = await p.locator('.zoom-surface').boundingBox();
  const beforePan = await p.evaluate(() => panX);
  await p.mouse.move(v.x + 120, v.y + 225);
  await p.mouse.down();
  await p.mouse.move(v.x + 33, v.y + 230, { steps: 12 });
  await p.mouse.up();
  assert((await p.evaluate(() => panX)) < beforePan - 50);
  await check(
    () => one('#zoom .close').getBoundingClientRect().bottom < viewer.getBoundingClientRect().top,
  );
  await click('.zoom-actions button:nth-child(2)');
  await check(() => magnification === 1 && panX === 0);
  await click('#zoom .close');
  await go('#library');
  await click('[data-screen=journal]');
  await wait(430);
  await check(
    () => page === 'journal' && one('.tour-controls').getBoundingClientRect().bottom < innerHeight,
  );
  await go('#overview');
  await click('.motion');
  await check(() => motionOff());
  await go('.hero', -410);
  await check(() => flight.hidden && !tour.classList.contains('guided'));
  await p.reload();
  await check(() => motionOff());
  await p.close();
  log('mobile navigation, zoom, panning, tabs, motion preference OK');
}
async function fallback(b) {
  const p = await b.newPage({ viewport: { width: 1280, height: 665 }, reducedMotion: 'reduce' });
  const { click, check, go, until } = watch(p);
  await p.addInitScript(() => {
    const orig = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = function (type, ...args) {
      return type === 'webgl2' ? null : orig.call(this, type, ...args);
    };
  });
  await p.goto(pathToFileURL(path.join(__dirname, '../index.html')).href);
  await check(
    () =>
      motionOff() &&
      eqFallback.hidden === false &&
      one('.compare').disabled &&
      motion.hidden &&
      audio.paused,
  );
  await go('#visual', 70);
  await check(
    () => theatre.classList.contains('fallback') && one('.silk').getBoundingClientRect().width > 900,
  );
  await click('.visual-play');
  await until(() => !audio.paused && audio.currentTime > 0);
  await check(() => !lights && !currentFrame);
  await go('#library');
  await click('[data-screen=journal]');
  await check(() => page === 'journal');
  await p.close();
  log('file URL, reduced motion, no WebGL and no audio processing OK');
}
(async () => {
  const b = await engine.launch(engine === chromium ? { channel: 'chrome', args: ['--mute-audio'] } : {});
  try {
    for (const job of [desktop, mobile, fallback])
      try {
        await job(b);
      } catch (e) {
        errors.push(job.name);
        log('FAIL', job.name, e.message, e.stack.slice(-480));
        for (const c of b.contexts())
          for (const p of c.pages()) {
            log(
              await p.evaluate(() => [
                location.hash,
                scrollY,
                typeof index !== 'undefined' && index,
                document.querySelector('audio')?.currentTime,
                document.querySelector('audio')?.paused,
                document.querySelector('dialog[open]')?.id,
              ]),
            );
            await p.close();
          }
      }
    assert.deepEqual(errors, []);
    log('PASSED');
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
