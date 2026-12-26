// Exercise the static package under its project path or a deployed copy.
const { chromium, webkit } = require('playwright');
const assert = require('node:assert/strict');
const base = process.argv[2] || 'http://127.0.0.1:4870/';

async function check(browser, mobile) {
  const ctx = await browser.newContext(mobile ?
    { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true } :
    { viewport: { width: 1280, height: 800 } });
  const p = await ctx.newPage();
  p.setDefaultTimeout(12000);
  const errors = [];
  p.on('pageerror', e => errors.push(e.message));
  p.on('response', r => { if (r.status() >= 400) errors.push(r.url()); });
  await p.goto(base + (mobile ? 'en.html' : ''));
  const english = 'guide-en.html', chinese = 'guide.html';
  const links = p.locator('.guide-link');
  const checkLinks = async name => {
    assert.deepEqual(await links.evaluateAll(nodes => nodes.map(node => node.getAttribute('href'))), [name, name]);
    assert.equal(await links.last().innerText(), name === english ? 'User guide' : '使用指南');
  };
  await checkLinks(mobile ? english : chinese);
  await p.locator('.lang').click();
  await checkLinks(mobile ? chinese : english);
  const name = mobile ? chinese : english;
  const other = mobile ? english : chinese;
  await links.nth(mobile ? 1 : 0).click();
  await p.waitForURL(base + name);
  assert.equal(ctx.pages().length, 1);
  assert.equal(await p.evaluate(() => document.documentElement.scrollWidth === innerWidth), true);
  const menu = p.locator('aside button');
  if (mobile) await menu.click();
  const search = p.locator('input[type=search]');
  await search.fill('zzzeroresults');
  assert.ok(await p.locator('[role=status]').isVisible());
  await search.press('Escape');
  assert.ok(await p.locator('[role=status]').isHidden());
  await search.fill('LRC');
  await search.press('Enter');
  const active = async id => {
    await p.waitForFunction(hash => document.querySelector('nav a[aria-current]')?.hash === hash, '#' + id);
    assert.ok(await p.evaluate(id => {
      const y = document.getElementById(id).getBoundingClientRect().top;
      return y >= document.querySelector('header').getBoundingClientRect().bottom && y < innerHeight / 2;
    }, id));
  };
  await active('lyrics');
  if (mobile) assert.equal(await menu.getAttribute('aria-expanded'), 'false');
  await p.locator('.lang').click();
  await p.waitForURL(base + other + '#lyrics');
  await active('lyrics');
  await p.evaluate(() => document.querySelector('#migration').scrollIntoView());
  await active('migration');
  await p.locator('.lang').click();
  await p.waitForURL(base + name + '#migration');
  await active('migration');
  if (mobile) await menu.click();
  await p.locator('nav a[href="#shortcuts"]').click();
  await active('shortcuts');
  await p.locator('footer a[href="#top"]').click();
  await p.waitForFunction(() => scrollY === 0 && !document.querySelector('.lang').hash);
  assert.deepEqual(errors, []);
  await ctx.close();

  const staticPage = await browser.newPage({ javaScriptEnabled: false });
  await staticPage.goto(base + other + '#migration');
  assert.ok(await staticPage.locator('#migration p').first().isVisible());
  assert.equal(await staticPage.locator('nav a').count(), 13);
  await staticPage.locator('.lang').click();
  await staticPage.waitForURL(base + name);
  await staticPage.close();
  console.log(browser.browserType().name(), mobile ? 'mobile' : 'desktop', 'guide and no-script edition OK');
}

(async () => {
  for (const engine of [chromium, webkit]) {
    const browser = await engine.launch(engine === chromium ? { channel: 'chrome', args: ['--mute-audio'] } : {});
    try {
      for (const mobile of [false, true]) await check(browser, mobile);
    } finally {
      await browser.close();
    }
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
