"""Build the static site from an allowlist. Never ship the local Mac installer."""
import base64
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

from publish import public_files

root = Path(__file__).resolve().parent
output = root.parent / 'dist' / 'Miyuvo-Website.zip'
files = [
    'style.css', 'site.js', 'guide.css', 'guide.js', 'counts.js', 'scene.js', 'assets/arm.svg', 'assets/vinyl.webp',
    'assets/haze.webp', 'assets/nocturne.webp', 'assets/app.png', 'assets/sessions.js',
    'assets/share.jpg', 'assets/share-en.jpg', 'assets/favicon.svg', 'assets/favicon-32.png',
]
files += [f'assets/scene-{art}.webp' for art in ('jazz', 'moon', 'mist', 'pool', 'piano')]
files += [f'assets/{screen}-{mode}.webp' for screen in ('tracks', 'listening', 'journal')
          for mode in ('dark', 'light')]

# Each original instrumental has one label, an audio file and a timed spectrum.
data = (root / 'assets/sessions.js').read_text(encoding='utf-8').strip()
sessions = json.loads(data.removeprefix('const sessions = ').removesuffix(';'))
songs = ('mist', 'tides', 'orbit', 'amber', 'folio')
if tuple(item['id'] for item in sessions) != songs:
    raise ValueError('Session order must match the cues and artwork in site.js')
for item in sessions:
    song = item['id']
    files.extend(f'assets/{song}{suffix}' for suffix in ('.mp3', '.webp', '-spectrum.js'))
    js = (root / f'assets/{song}-spectrum.js').read_text(encoding='utf-8').strip()
    prefix = f"addSpectrum('{song}','"
    if not js.startswith(prefix):
        raise ValueError(f'Mismatched spectrum for {song}')
    samples = base64.b64decode(js[len(prefix):].split("'")[0], validate=True)
    if len(samples) % 32 or abs(len(samples) / 32 / 20 - item['duration']) > 1:
        raise ValueError(f'Invalid 32-band spectrum or timing for {song}')

# Keep README images on Pages so GitHub can serve them via its image proxy.
readme_images = ['miyuvo.jpg', 'player-light.jpg', 'player-dark.jpg']
notices = ['LICENSE', 'legal/CC-BY-SA-4.0.txt', 'RIGHTS.md',
           'TRADEMARKS.md', 'THIRD_PARTY_NOTICES.md']
html = (root / 'index.html').read_text(encoding='utf-8')
pages = public_files(html)
for file in files:
    src = root / file
    if not src.is_file() or src.resolve() != src:
        raise ValueError(f'Invalid site asset {file}')
output.parent.mkdir(exist_ok=True)
with ZipFile(output, 'w', compression=ZIP_DEFLATED) as archive:
    for name in notices:
        path = root.parent / name
        if not path.is_file() or path.resolve() != path:
            raise ValueError(f'Invalid notice {name}')
        archive.write(path, name)
    for name, content in pages.items():
        archive.writestr(name, content)
    for name in readme_images:
        archive.write(root.parent / 'docs/images' / name, 'assets/' + name)
    for file in files:
        archive.write(root / file, file)
with ZipFile(output) as archive:
    if archive.testzip() is not None or b'data-workspace' in archive.read('index.html'):
        raise ValueError('Website archive verification failed')
    print(output.name, len(archive.namelist()), 'files,', output.stat().st_size, 'bytes')
