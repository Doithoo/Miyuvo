"""Render both locales and their discovery files without running the player."""
from html import escape
from html.parser import HTMLParser
import json
import re

import guide as manual

SITE = 'https://doithoo.github.io/Miyuvo/'
REPO = 'https://github.com/Doithoo/Miyuvo'
PAGES = {'zh-Hans': SITE, 'en': SITE + 'en.html'}
MARKER = '<!-- Publishing inserts absolute links and structured data here. -->'


class Page(HTMLParser):
    """Translate text-only nodes while preserving SVG, scripts and whitespace."""

    def __init__(self, source, english):
        super().__init__()
        self.english = english
        self.source = source
        self.offsets = [0] + [m.end() for m in re.finditer('\n', source)]
        self.edits = []
        self.text_node = None
        self.faq = []
        self.in_faq = False
        self.feed(source)
        self.close()

    def position(self):
        line, column = self.getpos()
        return self.offsets[line - 1] + column

    def handle_starttag(self, tag, attrs):
        if self.text_node:
            raise ValueError('data-en requires text only')
        attr = dict(attrs)
        start = self.position()
        raw = self.get_starttag_text()
        end = start + len(raw)
        if attr.get('id') == 'faq':
            self.in_faq = True
        if tag == 'html' and self.english:
            raw = '<html lang="en">'
        if self.english and attr.get('href') == manual.FILES[0]:
            raw = raw.replace(f'href="{manual.FILES[0]}"', f'href="{manual.FILES[1]}"')
        if attr.get('class') == 'lang' and self.english:
            raw = '<a class="lang" href="./" hreflang="zh-Hans" aria-label="切换到中文">'
        if tag == 'a' and attr.get('href', '').startswith('https://github.com/'):
            if attr.get('target') != '_blank' or not {'noopener', 'noreferrer'} <= set(attr.get('rel', '').split()):
                raise ValueError('GitHub links must open safely in a new tab')
            if 'package' in attr.get('class', '').split():
                self.download = attr['href']
        if self.english and 'data-label' in attr:
            raw = raw.replace('aria-label="', 'data-original="', 1)
            raw = raw.replace('data-label=', f'aria-label="{escape(attr["data-label"])}" data-label=', 1)
        if attr.get('name') == 'description':
            self.description = attr['data-description-en'] if self.english else attr['content']
            if self.english:
                raw = raw.replace('content="', 'data-description-zh="', 1)
                raw = raw.replace('data-description-en=', f'content="{escape(self.description)}" data-description-en=')
        if raw != self.source[start:end]:
            # The translation below inserts data-zh before the closing angle
            # bracket. Keep attribute edits disjoint from that insertion.
            self.edits.append((start, end - 1, raw[:-1]))
        if 'data-en' in attr:
            self.text_node = tag, start, end, attr['data-en']

    def handle_endtag(self, tag):
        if tag == 'section':
            self.in_faq = False
        if not self.text_node:
            return
        name, start, end, translation = self.text_node
        if tag != name:
            raise ValueError(f'Unbalanced translated element {name}')
        zh = ' '.join(self.source[end:self.position()].split())
        value = translation if self.english else zh
        if self.english:
            self.edits.append((end - 1, self.position(), f' data-zh="{escape(zh)}">{escape(value)}'))
        if tag == 'title':
            self.title = value
        if self.in_faq and tag in ('summary', 'p'):
            self.faq.append(value)
        self.text_node = None

    def render(self):
        page = self.source
        for start, end, text in reversed(self.edits):
            page = page[:start] + text + page[end:]
        if self.english:
            page = page.replace('<span>EN</span>', '<span>中文</span>')
        page = re.sub(r'\s+data-workspace\b', '', page)
        return page.replace(MARKER, self.metadata())

    def metadata(self):
        locale, other = ('en_US', 'zh_CN') if self.english else ('zh_CN', 'en_US')
        url = PAGES['en' if self.english else 'zh-Hans']
        image = SITE + ('assets/share-en.jpg' if self.english else 'assets/share.jpg')
        tags = [
            f'<link rel="canonical" href="{url}" />',
            *(f'<link rel="alternate" hreflang="{code}" href="{link}" />' for code, link in PAGES.items()),
            f'<link rel="alternate" hreflang="x-default" href="{SITE}" />',
            '<meta name="robots" content="index,follow,max-image-preview:large" />',
            '<meta property="og:type" content="website" />',
            '<meta property="og:site_name" content="Miyuvo" />',
            f'<meta property="og:url" content="{url}" />',
            f'<meta property="og:locale" content="{locale}" />',
            f'<meta property="og:locale:alternate" content="{other}" />',
            '<meta property="og:image:width" content="1200" />',
            '<meta property="og:image:height" content="630" />',
            '<meta name="twitter:card" content="summary_large_image" />',
        ]
        for attr, kind in [('property', 'og'), ('name', 'twitter')]:
            for field, value in [('title', self.title), ('description', self.description),
                                 ('image', image), ('image:alt', 'Miyuvo · Music for Mac')]:
                tags.append(f'<meta {attr}="{kind}:{field}" content="{escape(value)}" />')
        app = {
            '@type': 'SoftwareApplication', '@id': SITE + '#app',
            'name': 'Miyuvo', 'alternateName': '觅悠', 'url': SITE,
            'description': self.description, 'applicationCategory': 'MultimediaApplication',
            'applicationSubCategory': 'Music player', 'operatingSystem': 'macOS 14+',
            'processorRequirements': 'Apple silicon (arm64)', 'inLanguage': 'zh-CN',
            'softwareVersion': self.version, 'downloadUrl': self.download, 'image': image,
            'screenshot': SITE + 'assets/listening-dark.webp', 'sameAs': REPO,
            'license': REPO + '/blob/v' + self.version + '/LICENSE', 'isAccessibleForFree': True,
            'releaseNotes': REPO + '/releases/tag/v' + self.version,
            'offers': {'@type': 'Offer', 'price': '0', 'priceCurrency': 'USD'},
        }
        if not self.faq or len(self.faq) % 2:
            raise ValueError('FAQ requires a question and answer in every entry')
        faq = {'@type': 'FAQPage', '@id': url + '#faq', 'about': {'@id': app['@id']},
               'inLanguage': 'en' if self.english else 'zh-CN',
               'mainEntity': [
                   {'@type': 'Question', 'name': question,
                    'acceptedAnswer': {'@type': 'Answer', 'text': answer}}
                   for question, answer in zip(self.faq[::2], self.faq[1::2])]}
        graph = json.dumps({'@context': 'https://schema.org', '@graph': [app, faq]}, ensure_ascii=False)
        tags.append('<script type="application/ld+json">' + graph.replace('<', r'\u003c') + '</script>')
        return '\n    '.join(tags)

    @property
    def version(self):
        return re.fullmatch(re.escape(REPO) + r'/releases/download/v(\d+\.\d+\.\d+)/Miyuvo-\1-arm64.dmg',
                            self.download).group(1)


def public_files(source):
    if source.count(MARKER) != 1 or source.count('data-workspace') != 1:
        raise ValueError('Missing metadata or local preview marker')
    zh, en = Page(source, False), Page(source, True)
    guides = {name: manual.render(source, SITE, REPO, zh.version, name == manual.FILES[1])
              for name in manual.FILES}
    locations = list(PAGES.values()) + [SITE + name for name in guides]
    urls = ''.join(f'  <url><loc>{url}</loc></url>\n' for url in locations)
    sitemap = ('<?xml version="1.0" encoding="UTF-8"?>\n'
               '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + urls + '</urlset>\n')
    guide = f"""# Miyuvo · 觅悠

> Miyuvo is a free, native music player for Mac. The player code is licensed under AGPL-3.0-only. The app interface is in Simplified Chinese. The product site has Chinese and English editions.

Miyuvo {zh.version} runs on Apple silicon Macs with macOS 14 or later. It is ad hoc signed and has not been notarized by Apple. No account is needed to use local files, public Audius tracks or SomaFM radio. Playlists do not grant playback rights. Library and listening history are stored locally by default.

## Official pages

- [中文官网]({SITE}): 黑胶试听、同步歌词、智能歌单、音乐足迹、四种音乐律动和五段均衡器。
- [English overview]({PAGES['en']}): Interactive demonstrations with original instrumental previews.
- [Installation and compatibility]({PAGES['en']}#faq): Offline playback, migration and privacy.
- [Miyuvo {zh.version}]({REPO}/releases/tag/v{zh.version}): Apple silicon DMG, checksums and release notes.
- [Corresponding source for Miyuvo {zh.version}]({REPO}/tree/v{zh.version}): SwiftUI, AppKit and AVFoundation.
- [Licensing scope]({REPO}/blob/v{zh.version}/COPYRIGHT.md): AGPL-3.0-only for code and CC BY-SA 4.0 for guide text.
- [中文使用指南]({SITE}guide.html): 本地音乐、播放音源、备份与快捷键。
- [English user guide]({SITE}guide-en.html): Installation, lyrics, sources, migration and keyboard shortcuts.
- [Reviews and feedback]({PAGES['en']}#feedback) · [Public issues]({REPO}/issues)
- [Version history]({REPO}/blob/main/CHANGELOG.md)
"""
    return {**guides, 'index.html': zh.render(), 'en.html': en.render(), 'sitemap.xml': sitemap,
            'robots.txt': f'User-agent: *\nAllow: /\nSitemap: {SITE}sitemap.xml\n',
            'llms.txt': guide, '.nojekyll': ''}
