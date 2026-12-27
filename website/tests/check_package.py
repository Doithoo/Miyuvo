"""Verify the ZIP as served under a GitHub Pages project path, without network I/O."""
from html.parser import HTMLParser
import json
from pathlib import Path
import plistlib
import re
import xml.etree.ElementTree as ET
from zipfile import ZipFile

repo = Path(__file__).resolve().parents[2]
site = 'https://doithoo.github.io/Miyuvo/'
github = 'https://github.com/Doithoo/Miyuvo'
version = plistlib.loads((repo / 'Info.plist').read_bytes())['CFBundleShortVersionString']
source_url = f'{github}/tree/v{version}'
license_url = f'{github}/blob/v{version}/LICENSE'
scope_url = f'{github}/blob/v{version}/COPYRIGHT.md'


class Links(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.links = []
        self.ids = set()
        self.meta = {}
        self.canonical = None
        self.languages = {}
        self.icons = []
        self.feed(html)
        self.close()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if 'id' in a:
            self.ids.add(a['id'])
        if tag == 'link' and a.get('rel') == 'icon':
            # Cache keys belong to the URL, not the path inside the ZIP.
            assert a['href'].endswith('?v=2')
            a['href'] = a['href'].removesuffix('?v=2')
            self.icons.append((a['type'], a['sizes'], a['href']))
        if tag == 'link' and a.get('rel') == 'alternate':
            self.languages[a['hreflang']] = a['href']
        if tag == 'link' and a.get('rel') == 'canonical':
            self.canonical = a['href']
        if tag == 'meta':
            self.meta[a.get('name', a.get('property'))] = a.get('content')
        if tag == 'a' and a.get('href', '').startswith('guide'):
            assert not a.get('target')
        if tag == 'a' and a.get('href', '').startswith('https:'):
            assert a['href'].startswith(github)
            assert a['target'] == '_blank' and {'noopener', 'noreferrer'} <= set(a['rel'].split())
        if tag in ('a', 'use', 'img', 'script', 'audio', 'link'):
            self.links.extend(a[k] for k in ['href', 'src'] if k in a)


with ZipFile(repo / 'dist/Miyuvo-Website.zip') as z:
    files = set(z.namelist())
    assert len(files) == len(z.namelist())
    notices = {'LICENSE', 'LICENSES/CC-BY-SA-4.0.txt', 'COPYRIGHT.md',
               'TRADEMARKS.md', 'THIRD_PARTY_NOTICES.md'}
    for name in notices:
        assert z.read(name) == (repo / name).read_bytes(), name
    assert all(p in notices or p.startswith('assets/') or p in (
        'index.html', 'en.html', 'style.css', 'site.js', 'scene.js',
        'guide.html', 'guide-en.html', 'guide.css', 'guide.js',
        '.nojekyll', 'robots.txt', 'sitemap.xml', 'llms.txt') for p in files)
    assert not any('..' in p or p.endswith(('.dmg', '.zip', '.py', '.md')) for p in files - notices)
    urls = {x.text for x in ET.fromstring(z.read('sitemap.xml')).findall('.//{*}loc')}
    guides = {'zh-CN': 'guide.html', 'en': 'guide-en.html'}
    assert urls == {site, site + 'en.html', site + 'guide.html', site + 'guide-en.html'}
    icons = [('image/png', '32x32', 'assets/favicon-32.png'),
             ('image/svg+xml', 'any', 'assets/favicon.svg')]
    png = z.read(icons[0][2])
    assert png.startswith(b'\x89PNG\r\n\x1a\n') and png[16:24] == (32).to_bytes(4, 'big') * 2
    svg = ET.fromstring(z.read(icons[1][2]))
    assert svg.get('viewBox') == '0 0 16 16'
    assert svg.find('{*}rect') is None and svg.find('{*}path') is not None
    assert 'prefers-color-scheme: dark' in svg.findtext('{*}style', '')
    assert (site + 'sitemap.xml').encode() in z.read('robots.txt')
    assert github.encode() in z.read('llms.txt')
    assert b'AGPL-3.0-only' in z.read('llms.txt') and source_url.encode() in z.read('llms.txt')
    for readme in ['README.md', 'README.en.md']:
        content = (repo / readme).read_text()
        assert source_url in content and 'AGPL-3.0-only' in content
        for name in ('miyuvo.jpg', 'player-dark.jpg', 'player-light.jpg'):
            assert site + 'assets/' + name in content
            assert z.read('assets/' + name) == (repo / 'docs/images' / name).read_bytes()
    for page, lang, title in [('index.html', 'zh-CN', '免费开源'), ('en.html', 'en', 'Free, open-source')]:
        html = z.read(page).decode()
        expected = site if page == 'index.html' else site + page
        links = Links(html)
        assert links.icons == icons, page
        assert f'<html lang="{lang}">' in html and 'data-workspace' not in html
        assert ' MiB' in html and ' MB' not in html
        assert '内测' not in html and 'beta link' not in html
        assert links.canonical == links.meta['og:url'] == expected
        assert links.languages == {'zh-Hans': site, 'en': site + 'en.html', 'x-default': site}
        assert title in links.meta['og:title'] == links.meta['twitter:title']
        assert links.meta['og:image'] == links.meta['twitter:image']
        assert links.meta['og:image'].removeprefix(site) in files
        assert links.links.count(github) == 3
        assert 'feedback' in links.ids and '#feedback' in links.links
        for template in ('review.md', 'bug.md', 'idea.md'):
            assert (repo / '.github/ISSUE_TEMPLATE' / template).is_file()
            assert github + '/issues/new?template=' + template in links.links
        assert github + '/issues?q=is%3Aissue%20label%3Alistening-note' in links.links
        assert 'labels: "listening-note"' in (repo / '.github/ISSUE_TEMPLATE/review.md').read_text()
        assert links.links.count(guides[lang]) == 2
        assert '/blob/main/docs/Guide.md' not in html and '>data-zh=' not in html
        for target in links.links:
            if target.startswith('#'):
                assert target[1:] in links.ids, target
            else:
                assert target in files or target.startswith(('https://', './')), target
        graph = json.loads(re.search(r'<script type="application/ld\+json">(.*?)</script>', html)[1])
        app, faq = graph['@graph']
        assert app['softwareVersion'] == version and app['license'] == license_url
        assert {source_url, license_url, scope_url} <= set(links.links)
        assert 'AGPL-3.0-only' in faq['mainEntity'][0]['acceptedAnswer']['text']
        assert 'aggregateRating' not in app and 'review' not in app
        assert app['downloadUrl'] in links.links and app['softwareVersion'] in app['downloadUrl']
        assert app['description'] == links.meta['description'] == links.meta['og:description']
        assert faq['inLanguage'] == lang and len(faq['mainEntity']) == html.split('id="faq"')[1].split('</section>')[0].count('<details>')
        for entry in faq['mainEntity']:
            assert entry['name'] in ' '.join(html.split())
        for readme in ['README.md', 'README.en.md']:
            assert app['downloadUrl'] in (repo / readme).read_text()
        print(page, 'metadata, navigation, release and', len(faq['mainEntity']), 'FAQ entries OK')
    chapters = []
    for lang, page in guides.items():
        html = z.read(page).decode()
        links = Links(html)
        assert links.icons == icons, page
        assert f'<html lang="{lang}">' in html
        assert links.canonical == links.meta['og:url'] == site + page
        assert links.languages == {'zh-Hans': site + 'guide.html', 'en': site + 'guide-en.html',
                                   'x-default': site + 'guide.html'}
        assert (site + page).encode() in z.read('llms.txt')
        assert (set(guides.values()) - {page}) <= set(links.links)
        assert {'guide.js', 'guide.css', github, github + '/releases/latest'} <= set(links.links)
        for link in links.links:
            path, _, anchor = link.partition('#')
            if not path:
                assert anchor in links.ids
            else:
                assert path in files or path == './' or path.startswith('https://'), link
        graph = json.loads(re.search(r'<script type="application/ld\+json">(.*?)</script>', html)[1])
        assert graph['inLanguage'] == lang and graph['about']['softwareVersion'] == app['softwareVersion']
        assert graph['license'] == 'https://creativecommons.org/licenses/by-sa/4.0/'
        assert graph['about']['license'] == license_url
        assert {source_url, scope_url} <= set(links.links)
        assert 'CC BY-SA 4.0' in html and 'AGPL-3.0-only' in html
        ids = [entry['url'].removeprefix(site + page + '#') for entry in graph['hasPart']]
        assert len(ids) == len(set(ids)) == html.count('<section ')
        assert {'start', 'lyrics', 'migration', 'shortcuts'} <= set(ids) <= links.ids
        assert all('#' + key in links.links for key in ids)
        chapters.append(ids)
        print(page, len(ids), 'chapters, localized navigation and metadata OK')
    assert chapters[0] == chapters[1]
