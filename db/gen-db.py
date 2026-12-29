#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the MiSTer Downloader's database of these cores: cores.json + db/channel.json -> SITE/g<generation>/db.json.
usage: gen-db.py [--timestamp EPOCH] [--cache DIR] SITE

Every file is downloaded and checked before its MD5 goes in. db/README.md explains the choices."""
import argparse
import concurrent.futures
import hashlib
import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
PORTS = 'mcfbytes/MiSTer-de25-ports'
DB_ID = 'de25_nano_cores'      # the section's name in every user's downloader.ini: never change it
IN_PROGRESS = '._downloader_in_progress'   # the Downloader's own suffix for a file that replaces another


def die(text):
    sys.exit('gen-db: ' + text)


def md5(data):
    return hashlib.md5(data, usedforsecurity=False).hexdigest()


def fetch(url, sha256, cache):
    """The bytes behind url, which must have this SHA-256; kept in cache under it."""
    kept = os.path.join(cache, sha256)
    if os.path.isfile(kept):
        with open(kept, 'rb') as f:
            data = f.read()
    else:
        for attempt in range(1, 5):
            try:
                with urllib.request.urlopen(url, timeout=60) as r:
                    data = r.read()
                break
            except OSError as e:
                if attempt == 4 or getattr(e, 'code', 500) == 404:
                    die('%s: %s' % (url, e))
                time.sleep(5 * attempt)
    if hashlib.sha256(data).hexdigest() != sha256:
        die('%s: wrong SHA-256' % url)
    with open(kept + '.part', 'wb') as f:
        f.write(data)
    os.replace(kept + '.part', kept)
    return data


def check_pair(name, rbf_name, rbf, manifest, hps_io_hash):
    """A .rbf must belong to its .json and to the start-up image in the board's flash, or the board refuses it."""
    man = json.loads(manifest)
    gen = man['base_generation']
    if man.get('manifest') != 1 or man['rbf'] != rbf_name or man['rbf_sha256'] != hashlib.sha256(rbf).hexdigest():
        die('%s: the .json does not describe the .rbf' % name)
    at = struct.unpack_from('<I', rbf, 0x408)[0] + 0x374
    if at != gen['hps_io_hash_offset'] or not rbf[at:at + 32].hex().upper() == gen['hps_io_hash'] == hps_io_hash:
        die('%s: built for another flash image' % name)


def downloads(name, core):
    """The release files of a core: {what: (url, sha256)}."""
    repo, tag = core.get('repo', PORTS), core['tag']
    if not re.fullmatch(r'[\w.-]+/[\w.-]+', repo, re.A) or not re.fullmatch(r'[\w.-]+', tag, re.A):
        die('%s: bad repository or tag' % name)
    if not re.fullmatch(r'_[A-Z][a-z]+(/cores)?', core['folder']) or not re.fullmatch(r'[\w-]+_20[0-9]{6}', core['file'], re.A):
        die('%s: bad place on the card' % name)
    base = 'https://github.com/%s/releases/download/%s/' % (repo, tag)
    if 'zip' in core:
        return {'zip': (base + core['zip'], core['zip_sha256'])}
    return {ext: ('%s%s.%s' % (base, core['file'], ext), core[ext + '_sha256']) for ext in ('json', 'rbf')}


def add_core(db, name, core, data, hps_io_hash):
    folder, stem, urls = core['folder'], core['file'], downloads(name, core)
    if 'zip' in core:
        packed = data['zip']
        with zipfile.ZipFile(io.BytesIO(packed)) as z:
            data = {ext: z.read('%s.%s' % (core['member'], ext)) for ext in ('json', 'rbf')}
    check_pair(name, core.get('member', stem) + '.rbf', data['rbf'], data['json'], hps_io_hash)
    short = stem[:-9].lower()
    # No tag "cores": the card's ini filters that one, because it marks the DE10-Nano's cores elsewhere.
    common = {'tags': [folder[1:].split('/')[0].lower(), re.sub('[^a-z0-9]', '', short)], 'tangle': [short + '_de25']}
    entries = {}
    for ext in ('json', 'rbf'):
        path = '%s/%s.%s' % (folder, stem, ext)
        if path.lower() in db['seen']:
            die('two cores want %s' % path)
        db['seen'].add(path.lower())
        entries[path] = {'hash': md5(data[ext]), 'size': len(data[ext]), **common}
        if 'zip' in core:
            entries[path].update(arc_id=short, arc_at='%s.%s' % (core['member'], ext))
        else:
            entries[path].update(url=urls[ext][0], tmp=path + IN_PROGRESS)
    db['folders'][folder] = {}
    if 'zip' in core:
        db['archives'][short] = {
            'format': 'zip', 'extract': 'selective', 'description': 'Extracting ' + name,
            'archive_file': {'hash': md5(packed), 'size': len(packed), 'url': urls['zip'][0]},
            'summary_inline': {'files': entries, 'folders': {}}}
    else:
        for path, entry in entries.items():
            db['json' if path.endswith('.json') else 'rbf'][path] = entry


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--timestamp', type=int, help='default: the time of the last commit')
    p.add_argument('--cache', help='keep the downloads here, for the next run')
    p.add_argument('--cores', default=os.path.join(HERE, '..', 'cores.json'))
    p.add_argument('--channel', default=os.path.join(HERE, 'channel.json'))
    p.add_argument('site')
    a = p.parse_args()
    if a.timestamp is None:
        a.timestamp = int(subprocess.check_output(['git', '-C', HERE, 'log', '-1', '--format=%ct'], text=True))
    with open(a.cores) as f:
        cores = json.load(f)
    with open(a.channel) as f:
        channel = json.load(f)
    generation, others = channel['generation'], channel['cores']
    if set(cores) & set(others):
        die('in both lists: %s' % ', '.join(sorted(set(cores) & set(others))))
    db = {'json': {}, 'rbf': {}, 'archives': {}, 'folders': {}, 'seen': set()}
    waiting = []
    with tempfile.TemporaryDirectory() as scratch, concurrent.futures.ThreadPoolExecutor(8) as pool:
        cache = a.cache or scratch
        os.makedirs(cache, exist_ok=True)
        for name, core in sorted({**cores, **others}.items()):
            jobs = {what: pool.submit(fetch, *source, cache) for what, source in downloads(name, core).items()}
            waiting.append((name, core, jobs))
        for name, core, jobs in waiting:
            add_core(db, name, core, {what: job.result() for what, job in jobs.items()}, channel['hps_io_hash'])
    # The .json files first: they are fetched in this order, and a .rbf without its .json does not run.
    out = {'v': 1, 'db_id': DB_ID, 'timestamp': a.timestamp, 'files': {**db['json'], **db['rbf']}, 'folders': db['folders']}
    if db['archives']:
        out['archives'] = db['archives']
    # The last databases of older generations stay at their addresses, for the cards that need them.
    old = os.path.join(HERE, 'old')
    for name in sorted(os.listdir(old)) if os.path.isdir(old) else []:
        g = re.fullmatch(r'g([0-9]+)\.json', name)
        if not g or int(g[1]) >= generation:
            die('db/old/%s: not an older generation' % name)
        os.makedirs(os.path.join(a.site, 'g' + g[1]), exist_ok=True)
        shutil.copyfile(os.path.join(old, name), os.path.join(a.site, 'g' + g[1], 'db.json'))
    where = os.path.join(a.site, 'g%d' % generation)
    os.makedirs(where, exist_ok=True)
    with open(os.path.join(where, 'db.json'), 'w') as f:
        json.dump(out, f, indent=1)
        f.write('\n')
    print('gen-db: g%d: %d cores' % (generation, len(cores) + len(others)))


main()
