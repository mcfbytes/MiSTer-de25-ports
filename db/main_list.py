#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes g<generation>/main.txt: which release of Main the update scripts of a DE25-Nano card install.
usage: main_list.py            print the list
       main_list.py --check    exit 0 when the published list is still right, 1 when it must be made again

First line "version size sha256 address", then "version - sha256" for every older release: only those are replaced on a
card. The newest release is taken by itself; "hold" in channel.json stops it at a version. db/README.md, "Main"."""
import json
import os
import re
import sys
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from release import die, fetch  # noqa: E402

PUBLISHED = 'https://mcfbytes.github.io/MiSTer-de25-ports/g%d/main.txt'


def number(version):
    m = re.fullmatch(r'v([0-9]+)\.([0-9]+)\.([0-9]+)', version)
    return tuple(int(x) for x in m.groups()) if m else None


def get(url):
    headers = {'User-Agent': 'gen-db'}
    if os.environ.get('GITHUB_TOKEN') and url.startswith('https://api.github.com/'):
        headers['Authorization'] = 'Bearer ' + os.environ['GITHUB_TOKEN']
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as r:
        return r.read()


def releases(main):
    """[(version, asset)], the newest first: published releases that have the DE25-Nano's file, up to "hold"."""
    found, page, hold = [], 1, main.get('hold')
    if hold and not number(hold):
        die('channel.json: hold is not a version like v1.2.3')
    while True:
        part = json.loads(get('https://api.github.com/repos/%s/releases?per_page=100&page=%d' % (main['repo'], page)))
        for r in part:
            if r['draft'] or r['prerelease'] or not number(r['tag_name']):
                continue
            if hold and number(r['tag_name']) > number(hold):
                continue
            found += [(r['tag_name'], a) for a in r['assets'] if a['name'] == main['file']]
        if len(part) < 100:
            break
        page += 1
    if not found:
        die('no release of Main has %s' % main['file'])
    return sorted(found, key=lambda f: number(f[0]), reverse=True)


def make(main):
    lines, newest = [], None
    for version, asset in releases(main):
        kind, _, digest = (asset.get('digest') or '').partition(':')
        if kind != 'sha256' or not re.fullmatch('[0-9a-f]{64}', digest):
            if newest is None:
                die('%s: GitHub gives no SHA-256 for %s' % (version, asset['name']))
            continue
        if newest is None:
            newest = (version, asset, digest)
            lines.append('%s %d %s %s' % (version, asset['size'], digest, asset['browser_download_url']))
        else:
            lines.append('%s - %s' % (version, digest))
    return '\n'.join(lines) + '\n', newest


def check_newest(newest, cache):
    """Downloads the release: the file, its .sha256 and what GitHub says must agree, and it must be a 64-bit ARM ELF."""
    version, asset, digest = newest
    url = asset['browser_download_url']
    data = fetch(url, digest, cache)
    if len(data) != asset['size'] or get(url + '.sha256').split()[0].decode() != digest:
        die('%s: size or .sha256 do not agree' % version)
    if data[:5] != b'\x7fELF\x02' or data[18:20] != b'\xb7\x00':
        die('%s: not a 64-bit ARM program' % version)


if __name__ == '__main__':
    with open(os.path.join(HERE, 'channel.json')) as f:
        channel = json.load(f)
    text = make(channel['main'])[0]
    if sys.argv[1:] == ['--check']:
        try:
            same = get(PUBLISHED % channel['generation']).decode() == text
        except urllib.error.HTTPError as e:
            print('main_list: the published list: HTTP %d' % e.code)
            same = False
        print('main_list: %s' % ('nothing new' if same else 'new: ' + text.split('\n')[0]))
        sys.exit(0 if same else 1)
    print(text, end='')
