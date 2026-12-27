// Send only fixed counter names from the official site. Local previews and forks stay offline.
(() => {
  const pages = new Map([
    ['/Miyuvo/', 'home-zh'],
    ['/Miyuvo/index.html', 'home-zh'],
    ['/Miyuvo/en.html', 'home-en'],
    ['/Miyuvo/guide.html', 'guide-zh'],
    ['/Miyuvo/guide-en.html', 'guide-en'],
  ]);
  const page = pages.get(location.pathname);
  if (location.origin !== 'https://doithoo.github.io' || !page) return;

  const endpoint = 'https://products-insights.pages.dev/count/4c227097-5e6d-4c15-a838-770ae386de9d/';
  const key = 'miyuvo.disableSiteCounts';
  const toggle = document.querySelector('#site-counts');
  const blocked = navigator.globalPrivacyControl === true || navigator.doNotTrack === '1';
  let unavailable = false;

  function enabled() {
    if (blocked || unavailable) return false;
    try {
      return localStorage.getItem(key) !== '1';
    } catch {
      unavailable = true;
      return false;
    }
  }

  function update() {
    toggle.checked = enabled();
    toggle.disabled = blocked || unavailable;
  }
  toggle.addEventListener('change', () => {
    try {
      if (toggle.checked) localStorage.removeItem(key);
      else localStorage.setItem(key, '1');
    } catch {
      unavailable = true;
    }
    update();
  });
  window.addEventListener('storage', update);
  window.addEventListener('pageshow', update);
  toggle.parentElement.hidden = false;
  update();

  function source() {
    if (!document.referrer) return 'direct';
    let ref;
    try {
      ref = new URL(document.referrer);
    } catch {
      return 'other';
    }
    if (ref.origin === location.origin && ref.pathname.startsWith('/Miyuvo/')) return 'internal';
    const matches = (...domains) => domains.some(d => ref.hostname === d || ref.hostname.endsWith('.' + d));
    if (matches('github.com')) return 'github';
    if (matches('chatgpt.com', 'claude.ai', 'perplexity.ai', 'gemini.google.com', 'deepseek.com')) return 'ai';
    if (matches('google.com', 'google.com.hk', 'google.co.jp', 'google.co.uk', 'bing.com', 'baidu.com',
                'duckduckgo.com', 'search.yahoo.com', 'sogou.com', 'so.com')) return 'search';
    if (matches('x.com', 't.co', 'reddit.com', 'news.ycombinator.com', 'v2ex.com', 'zhihu.com',
                'bilibili.com', 'weibo.com', 'xiaohongshu.com', 'threads.net')) return 'social';
    return 'other';
  }

  function count(event) {
    if (!enabled()) return;
    fetch(endpoint + event, {
      method: 'POST', credentials: 'omit', referrerPolicy: 'no-referrer',
      keepalive: true, redirect: 'error',
    }).catch(() => {});
  }

  // BEGIN visitorCounter
  // The browser keeps a UTC date, a coarse channel and a converted flag.
  // No persistent identifier, complete URL or free-form campaign value is sent.
  function visitorCounter(storageKey, endpoint, enabled, source) {
    const campaigns = new Set(['github', 'search', 'social', 'ai', 'newsletter', 'reddit',
      'x', 'v2ex', 'producthunt', 'bilibili', 'xiaohongshu', 'zhihu', 'wechat', 'community']);
    const valid = new Set([...campaigns, 'direct', 'internal', 'other']);
    return (converted = false) => {
      if (!enabled()) return;
      const day = new Date().toISOString().slice(0,10);
      const send = event => fetch(endpoint + 'v2-' + event, {
        method: 'POST', credentials: 'omit', referrerPolicy: 'no-referrer',
        keepalive: true, redirect: 'error',
      }).catch(() => {});
      try {
        const [saved, channel, clicked] = (localStorage.getItem(storageKey) || '').split('|');
        const fresh = saved !== day || !valid.has(channel);
        const campaign = new URLSearchParams(location.search).get('utm_source')?.toLowerCase();
        const first = fresh ? (campaigns.has(campaign) ? campaign : source()) : channel;
        if (!valid.has(first)) return;
        if (fresh || (converted && clicked !== '1')) {
          localStorage.setItem(storageKey, [day, first, converted ? 1 : 0].join('|'));
          if (fresh) send('visit-' + first);
          if (converted) send('convert-' + first);
        }
      } catch { /* Storage unavailable. Never fall back to fingerprinting. */ }
    };
  }
  // END visitorCounter
  const visit = visitorCounter('miyuvo.dayChannel',
    'https://products-insights.pages.dev/count/4c227097-5e6d-4c15-a838-770ae386de9d/', enabled, source);
  function view() {
    visit();
    if (!enabled()) return;
    count(page);
    count('from-' + source());
  }
  if (document.prerendering) document.addEventListener('prerenderingchange', view, { once: true });
  else view();

  // Opening the dialog or copying the release URL is not a download click.
  const download = document.querySelector('#download a.package');
  download?.addEventListener('click', () => { visit(true); count('download'); });
  download?.addEventListener('auxclick', event => {
    if (event.button === 1) { visit(true); count('download'); }
  });
})();
