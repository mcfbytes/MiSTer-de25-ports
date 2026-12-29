#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the MiSTer Downloader's database of these cores: cores.json + db/channel.json -> SITE/g<generation>/db.json.
Beside it goes main.txt, the release of Main for the same cards (main_list.py).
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
import subprocess
import sys
import tempfile
import urllib.parse
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import main_list  # noqa: E402
from release import base_url, check_pair, die, download, fetch, sha256  # noqa: E402

DB_ID = 'de25_nano_cores'      # the section's name in every user's downloader.ini: never change it
IN_PROGRESS = '._downloader_in_progress'   # the Downloader's own suffix for a file that replaces another


def md5(data):
    return hashlib.md5(data, usedforsecurity=False).hexdigest()


def downloads(name, core):
    """The release files that the database needs: {what: (url, sha256)}."""
    base = base_url(name, core)
    if 'zip' in core:
        return {'zip': (base + core['zip'], core['zip_sha256'])}
    return {ext: ('%s%s.%s' % (base, core['file'], ext), core[ext + '_sha256']) for ext in ('json', 'rbf')}


def add_core(db, name, core, data, hps_io_hash):
    folder, stem, urls = core['folder'], core['file'], downloads(name, core)
    member = core.get('member', stem)
    if 'zip' in core:
        packed = data['zip']
        with zipfile.ZipFile(io.BytesIO(packed)) as z:
            data = {ext: z.read('%s.%s' % (member, ext)) for ext in ('json', 'rbf')}
    for ext, content in data.items():
        if core.get(ext + '_sha256', sha256(content)) != sha256(content):
            die('%s: the .%s is not the one in the list' % (name, ext))
    check_pair(name, member + '.rbf', data['rbf'], data['json'], hps_io_hash)
    short = stem[:-9].lower()
    # No tag "cores": the card's ini filters that one, because it marks the DE10-Nano's cores elsewhere.
    common = {'tags': [folder[1:].split('/')[0].lower(), re.sub('[^a-z0-9]', '', short)], 'tangle': [short + '_de25']}
    entries = {}
    for ext in ('json', 'rbf'):
        path = '%s/%s.%s' % (folder, stem, ext)
        if path.lower() in db['seen']:
            die('two cores want %s' % path)
        db['seen'].add(path.lower())
        # tmp: the file gets its name only after its hash was right.
        entries[path] = {'hash': md5(data[ext]), 'size': len(data[ext]), 'tmp': path + IN_PROGRESS, **common}
        if 'zip' in core:
            entries[path].update(arc_id=short, arc_at='%s.%s' % (member, ext))
        else:
            entries[path].update(url=urls[ext][0])
    db['folders'][folder] = {}
    if 'zip' in core:
        db['archives'][short] = {
            'format': 'zip', 'extract': 'selective', 'description': 'Extracting ' + stem,
            'archive_file': {'hash': md5(packed), 'size': len(packed), 'url': urls['zip'][0]},
            'summary_inline': {'files': entries, 'folders': {}}}
    else:
        for path, entry in entries.items():
            db['json' if path.endswith('.json') else 'rbf'][path] = entry


def add_games(db, sources, cores):
    """The authors' own MRA files, from their databases: only the games whose core is in this one."""
    def plain(text):
        return re.sub('[^a-z0-9]', '', text.lower())

    # These databases tag an MRA file with "arcade-" and the file name of its core.
    want = {'arcade' + plain(re.sub('_[0-9]{8}$', '', c['file'])) for c in cores if c['folder'] == '_Arcade/cores'}
    for source in sources if want else []:
        data = download(source)
        if data[:2] == b'PK':
            with zipfile.ZipFile(io.BytesIO(data)) as z:
                data = z.read(z.namelist()[0])
        theirs = json.loads(data)
        names = {number: plain(tag) for tag, number in theirs.get('tag_dictionary', {}).items()}
        for path, f in theirs['files'].items():
            tags = {names.get(t, plain(str(t))) for t in f.get('tags', [])}
            if not path.endswith('.mra') or not tags & want or path.lower() in db['seen']:
                continue
            db['seen'].add(path.lower())
            db['mra'][path] = {'hash': f['hash'], 'size': f['size'], 'tags': ['arcade', 'mra'],
                               'url': f.get('url') or theirs['base_files_url'] + urllib.parse.quote(path)}
            for depth in range(1, path.count('/') + 1):
                db['folders'].setdefault('/'.join(path.split('/')[:depth]), {})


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
    if channel['form'] not in ('files', 'zips'):
        die('channel.json: form is "files" or "zips"')
    if set(cores) & set(others):
        die('in both lists: %s' % ', '.join(sorted(set(cores) & set(others))))
    db = {'json': {}, 'rbf': {}, 'mra': {}, 'archives': {}, 'folders': {}, 'seen': set()}
    waiting = []
    if channel['form'] == 'files':      # why: db/README.md, "Two files or one zip"
        cores = {n: {k: v for k, v in c.items() if k not in ('zip', 'zip_sha256')} for n, c in cores.items()}
    with tempfile.TemporaryDirectory() as scratch, concurrent.futures.ThreadPoolExecutor(8) as pool:
        cache = a.cache or scratch
        os.makedirs(cache, exist_ok=True)
        for name, core in sorted({**cores, **others}.items()):
            jobs = {what: pool.submit(fetch, *source, cache) for what, source in downloads(name, core).items()}
            waiting.append((name, core, jobs))
        for name, core, jobs in waiting:
            add_core(db, name, core, {what: job.result() for what, job in jobs.items()}, channel['hps_io_hash'])
        add_games(db, channel.get('games', []), {**cores, **others}.values())
        main_txt = None
        if 'main' in channel:
            main_txt, newest = main_list.make(channel['main'])
            main_list.check_newest(newest, cache)
    # The .json files first: they are fetched in this order, and a .rbf without its .json does not run.
    out = {'v': 1, 'db_id': DB_ID, 'timestamp': a.timestamp, 'files': {**db['json'], **db['rbf'], **db['mra']}, 'folders': db['folders']}
    if db['archives']:
        out['archives'] = db['archives']
    # The last databases of older generations stay at their addresses, for the cards that need them.
    old = os.path.join(HERE, 'old')
    for name in sorted(os.listdir(old)) if os.path.isdir(old) else []:
        g = re.fullmatch(r'g([0-9]+)\.(json|txt)', name)
        if not g or int(g[1]) >= generation:
            die('db/old/%s: not an older generation' % name)
        os.makedirs(os.path.join(a.site, 'g' + g[1]), exist_ok=True)
        shutil.copyfile(os.path.join(old, name), os.path.join(a.site, 'g' + g[1], 'db.json' if g[2] == 'json' else 'main.txt'))
    where = os.path.join(a.site, 'g%d' % generation)
    os.makedirs(where, exist_ok=True)
    with open(os.path.join(where, 'db.json'), 'w') as f:
        json.dump(out, f, indent=1)
        f.write('\n')
    if main_txt:
        with open(os.path.join(where, 'main.txt'), 'w') as f:
            f.write(main_txt)
    print('gen-db: g%d: %d cores, %d games, Main %s' % (generation, len(cores) + len(others), len(db['mra']), (main_txt or 'none').split()[0]))


main()
