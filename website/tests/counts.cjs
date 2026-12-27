// Test the packaged pages under their production URLs with every request intercepted.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { mkdtempSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const { chromium, webkit } = require('playwright');

const site = 'https://doithoo.github.io/Miyuvo/';
const endpoint = 'https://products-insights.pages.dev/count/4c227097-5e6d-4c15-a838-770ae386de9d/';

async function verify(engine, root) {
  const browser = await engine.launch(engine === chromium ? { channel: 'chrome' } : {});
  try {
    const ctx = await browser.newContext({ reducedMotion: 'reduce' });
    const page = await ctx.newPage();
    page.setDefaultTimeout(7000);
    const errors = [], received = [];
    page.on('pageerror', e => errors.push(e.message));
    await ctx.route('**/*', async route => {
      const request = route.request();
      const url = new URL(request.url());
      if (url.href.startsWith(site)) {
        return route.fulfill({ path: join(root, url.pathname.slice('/Miyuvo/'.length) || 'index.html') });
      }
      if (!url.href.startsWith(endpoint)) {
        errors.push(url.origin);
        return route.abort();
      }
      received.push({ event: url.href.slice(endpoint.length), headers: await request.allHeaders(),
        method: request.method(), body: request.postData() });
      return route.fulfill({ status: 204, headers: { 'Access-Control-Allow-Origin': new URL(site).origin } });
    });
    // Block the actual download, independently of the site's event listener.
    await page.addInitScript(() => {
      document.addEventListener('click', e => {
        if (e.target.closest('a.package')) e.preventDefault();
      }, true);
    });
    async function check(expected) {
      await page.waitForLoadState('networkidle');
      assert.deepEqual(received.map(x => x.event).sort(), expected.sort());
      for (const { headers, method, body } of received) {
        assert.equal(method, 'POST');
        assert.equal(headers.origin, new URL(site).origin);
        assert.equal(headers.referer, undefined);
        assert.equal(headers.cookie, undefined);
        assert.ok(!body);
      }
      received.length = 0;
    }
    await page.goto(site + '?private=never-send', { referer: 'https://github.com/Doithoo/Miyuvo' });
    await check(['home-zh', 'from-github', 'v2-visit-github']);
    await page.locator('.nav-get').click();
    await page.locator('#download .package span').click();
    await page.keyboard.press('Escape');
    await page.locator('.lang').click();
    await check(['download', 'v2-convert-github']);
    await page.locator('[data-open="privacy"]').click();
    await page.locator('#site-counts').uncheck();
    await page.keyboard.press('Escape');
    await page.locator('.nav-get').click();
    await page.locator('#download .package').click();
    await check([]);
    await page.goto(site + 'guide-en.html');
    await check([]);
    assert.equal(await page.locator('#site-counts').isChecked(), false);
    await page.locator('#site-counts').check();
    await page.goto(site + 'guide.html', { referer: site + 'guide-en.html#lyrics' });
    await check(['guide-zh', 'from-internal']);
    await page.goto(site + 'en.html', { referer: 'https://www.google.com/search?q=private' });
    await check(['home-en', 'from-search']);
    await page.goto(site + 'guide-en.html');
    await check(['guide-en', 'from-direct']);
    await page.evaluate(() => localStorage.removeItem('miyuvo.dayChannel'));
    await page.goto(site + '?utm_source=V2EX&private=never-send');
    await check(['home-zh', 'from-direct', 'v2-visit-v2ex']);
    await page.locator('.nav-get').click();
    await page.locator('#download .package').click();
    await page.locator('#download .package').click();
    await check(['download', 'download', 'v2-convert-v2ex']);
    await page.addInitScript(() => Object.defineProperty(navigator, 'globalPrivacyControl', { value: true }));
    await page.reload();
    await check([]);
    assert.ok(await page.locator('#site-counts').isDisabled());
    assert.deepEqual(errors, []);
    console.log(engine.name(), 'localized pages, referrer groups, downloads, privacy and opt-out OK');
  } finally {
    await browser.close();
  }
}

(async () => {
  const root = mkdtempSync(join(tmpdir(), 'miyuvo-counts-'));
  try {
    execFileSync('unzip', ['-q', 'dist/Miyuvo-Website.zip', '-d', root]);
    for (const engine of [chromium, webkit]) await verify(engine, root);
  } finally {
    rmSync(root, { recursive: true });
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
