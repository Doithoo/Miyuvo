"""Local-only preview. The only app file served is the verified installation DMG."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit, unquote
import hashlib
from io import BytesIO
import re

site = Path(__file__).resolve().parent
dmg = site.parent / 'dist/4.7.1/Miyuvo-4.7.1-arm64.dmg'
expected = 'bf2b50b92ed116d769750fbb5ca2de1e8c4294e8fcd74e93d2ffdc2d4c1b2d10'

class Preview(SimpleHTTPRequestHandler):
    def translate_path(self, path):
        route = unquote(urlsplit(path).path)
        if route == '/' + dmg.name:
            return str(dmg)
        if route in ('/', '/index.html', '/site.js', '/scene.js', '/style.css') or route.startswith('/assets/'):
            target = (site / route[1:]).resolve()
            if site in target.parents or target == site:
                return str(target)
        return str(site / '404')

    def send_head(self):
        # Browsers request byte ranges when scrubbing the short previews.
        file = Path(self.translate_path(self.path))
        if file.suffix != '.mp3' or not file.is_file():
            return super().send_head()
        data = file.read_bytes()
        total = len(data)
        part = self.headers.get('Range')
        if part:
            match = re.fullmatch(r'bytes=(\d*)-(\d*)', part)
            if not match or not any(match.groups()):
                self.send_error(416)
                return None
            start, end = match.groups()
            lo = int(start) if start else max(0, total - int(end))
            hi = min(total-1, int(end)) if end and start else total-1
            if lo > hi:
                self.send_response(416)
                self.send_header('Content-Range', f'bytes */{total}')
                self.end_headers()
                return None
            self.send_response(206)
            self.send_header('Content-Range', f'bytes {lo}-{hi}/{total}')
            data = data[lo:hi+1]
        else:
            self.send_response(200)
        self.send_header('Accept-Ranges', 'bytes')
        self.send_header('Content-Type', 'audio/mpeg')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        return BytesIO(data)

    def list_directory(self, path):
        self.send_error(404)

    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        if self.path == '/' + dmg.name:
            self.send_header('Content-Disposition', 'attachment; filename="' + dmg.name + '"')
        super().end_headers()

if __name__ == '__main__':
    if not dmg.is_file() or hashlib.sha256(dmg.read_bytes()).hexdigest() != expected:
        raise SystemExit('Miyuvo 4.7.1 DMG missing or SHA-256 mismatch. Open index.html for a design preview.')
    print('Miyuvo · http://127.0.0.1:4870/', flush=True)
    ThreadingHTTPServer(('127.0.0.1', 4870), Preview).serve_forever()
