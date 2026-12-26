"""Puts Twin's website together in build/website. Usage: python3 website/build.py (after ./package.sh).

The support list comes from the tables in README.md, and index.md is the README for visitors, so they always say the same.
"""
import datetime
import hashlib
import html
import json
import pathlib
import plistlib
import re
import shutil
import subprocess
import tomllib

HERE = pathlib.Path(__file__).resolve().parent
TWIN = HERE.parent
OUT = TWIN / 'build/website'
SOURCE = 'https://github.com/ksjc1995/twin'
TITLE = 'Twin: use two accounts of the same Mac app'
DESCRIPTION = ('Use two accounts of the same Mac app at once. Twin opens a second copy of Claude, ChatGPT, '
               'Slack or a terminal tool, with its own login. Free.')
FILM_DATE = '2026-12-26'
STATUS = {'✅': ('tested', 'Tested'), '🟡': ('limit', 'Tested, with a limit'), '⚪': ('untested', 'Not tested'), '❌': ('no', 'Not possible')}


def inline(text):
    """README text as HTML: only `code` has a meaning."""
    return re.sub(r'`([^`]+)`', r'<code>\1</code>', html.escape(text, quote=False))


def support(readme):
    """The tables between "## Support" and the next chapter, one list for each."""
    chapter = readme.split('\n## Support\n', 1)[1].split('\n## ', 1)[0]
    sections = []
    for part in chapter.split('\n### ')[1:]:
        title, _, body = part.partition('\n')
        rows = [[cell.strip() for cell in line.strip('|').split('|')] for line in body.splitlines() if line.startswith('| ')][1:]
        items = []
        for name, status, *note in (row for row in rows if not row[0].startswith('---')):
            kind, words = STATUS[status]
            detail = f'<small>{inline(note[0])}</small>' if note and note[0] else ''
            items.append(f'<li class="{kind}"><b>{inline(name)}</b><em>{words}</em>{detail}</li>')
        sections.append(f'<section><h3>{html.escape(title)}</h3><ul>{"".join(items)}</ul></section>')
    return '<div class="support">' + ''.join(sections) + '</div>'


def markdown(readme):
    """The README without its picture and the chapter for developers, with full addresses."""
    text = '# Twin\n' + readme.split('\n# Twin\n', 1)[1]
    text = re.sub(r'\n## Develop\n.*?\n---\n', '\n---\n', text, flags=re.S)
    return re.sub(r'\]\((?!https?://|#)([^)]+)\)', rf']({SOURCE}/blob/main/\1)', text)


def data(values):
    """What the page is, for search engines and agents (schema.org). No ratings: there are none."""
    address = values['address']
    text = json.dumps({'@context': 'https://schema.org', '@graph': [
        {
            '@type': 'SoftwareApplication', 'name': 'Twin', 'description': DESCRIPTION, 'url': f'{address}/',
            'applicationCategory': 'UtilitiesApplication', 'operatingSystem': 'macOS 14 or later',
            'softwareVersion': values['version'], 'fileSize': values['size'], 'downloadUrl': f'{address}/Twin.dmg',
            'image': f'{address}/icon.png', 'screenshot': f'{address}/share.jpg', 'sameAs': SOURCE,
            'offers': {'@type': 'Offer', 'price': 0, 'priceCurrency': 'USD'},
        },
        {
            '@type': 'VideoObject', 'name': 'Twin launch film', 'description': DESCRIPTION, 'uploadDate': FILM_DATE,
            'duration': 'PT33S', 'thumbnailUrl': f'{address}/film.jpg', 'contentUrl': f'{address}/film.mp4',
        },
    ]})
    return text.replace('<', '\\u003c')


def main():
    disk_image = TWIN / 'build/Twin.dmg'
    info = plistlib.loads((TWIN / 'Info.plist').read_bytes())
    project = tomllib.loads((HERE / 'wrangler.toml').read_text())['name']
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    readme = (TWIN / 'README.md').read_text()
    values = {
        'title': TITLE,
        'description': DESCRIPTION,
        'source': SOURCE,
        'support': support(readme),
        'version': info['CFBundleShortVersionString'],
        'size': f'{disk_image.stat().st_size / 1e6:.1f} MB',
        'address': f'https://{project}.pages.dev',
        'sha256': hashlib.sha256(disk_image.read_bytes()).hexdigest(),
        'today': datetime.date.today().isoformat(),
    }
    values['data'] = data(values)
    for name in ('index.html', 'robots.txt', 'sitemap.xml', 'llms.txt', '_redirects'):
        (OUT / name).write_text(re.sub(r'\{\{(\w+)\}\}', lambda match: values[match[1]], (HERE / name).read_text()))
    (OUT / 'index.md').write_text(markdown(readme))
    for name in ('404.html', 'style.css', 'site.js', '_headers', 'film.jpg', 'share.jpg'):
        shutil.copy(HERE / name, OUT)
    shutil.copy(TWIN / 'media/film.mp4', OUT)
    subprocess.run(['sips', '-s', 'format', 'png', '-Z', '256', TWIN / 'AppIcon.icns', '--out', OUT / 'icon.png'], check=True, capture_output=True)
    # publish.sh waits for this mark: the home page alone can stay the same when a header or the download link changes.
    parts = sorted(OUT.iterdir()) + sorted((HERE / 'functions').iterdir())
    (OUT / 'build.txt').write_text(hashlib.sha256(b''.join(part.name.encode() + part.read_bytes() for part in parts)).hexdigest())
    print(f'Built {OUT.relative_to(TWIN)}: {len(list(OUT.iterdir()))} files, {sum(f.stat().st_size for f in OUT.iterdir()) / 1e6:.1f} MB')


main()
