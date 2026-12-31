#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the MiSTer Downloader's database of these cores: cores.json + db/channel.json -> SITE/g<generation>/db.json.
Beside it goes main.txt, the release of Main for the same cards (main_list.py), and the games of the arcade cores.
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
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import main_list  # noqa: E402
import notices  # noqa: E402
from release import base_url, check_pair, die, fetch, mra_zips, sha256  # noqa: E402

DB_ID = 'de25_nano_cores'      # the section's name in every user's downloader.ini: never change it
PAGES = 'https://mcfbytes.github.io/MiSTer-de25-ports/'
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


def add_games(db, zips):
    """The MRA files of the arcade cores. zips: {url: (download, {the .rbf's name without its date: core})}.
    They go to Pages one by one, not as zips: db/README.md, "Games"."""
    started, every = set(), set()
    for url, (job, names) in sorted(zips.items()):
        every.update(names.values())
        with zipfile.ZipFile(io.BytesIO(job.result())) as z:
            for path in z.namelist():
                if path.endswith(('/', '.txt', '.md')):
                    continue
                if not re.fullmatch(r'_Arcade(/_[^/\\]+)*/[^/\\]+\.mra', path):
                    die('%s: %s is not an MRA file of the arcade folder' % (url, path))
                data = z.read(path)
                rbf = re.search(rb'<rbf[^>]*>\s*([^<]*?)\s*</rbf>', data)
                rbf = rbf[1].decode().lower() if rbf else ''
                rbf = rbf if rbf in names else 'arcade-' + rbf      # Main accepts both
                if rbf not in names:
                    die('%s: %s wants the core "%s", which is not in this release' % (url, path, rbf))
                started.add(names[rbf])
                # Linux's exFAT drops the dots at the end of a name, so the card has "_M.I.A" for "_M.I.A.".
                path = '/'.join(p.rstrip('.') for p in path.split('/'))
                if path.lower() in db['seen']:
                    die('two releases have ' + path)
                db['seen'].add(path.lower())
                # One tangle for all: when a game cannot be fetched, no old one is removed (one may be its old name).
                db['mra'][path] = {'hash': md5(data), 'size': len(data), 'url': '%sgames/%s.mra' % (PAGES, md5(data)),
                                   'tmp': path + IN_PROGRESS, 'tags': ['arcade', 'mra'], 'tangle': ['games_de25']}
                db['games'][md5(data)] = data
                for depth in range(1, path.count('/') + 1):
                    db['folders'].setdefault('/'.join(path.split('/')[:depth]), {})
    if every - started:
        die('no game for ' + ', '.join(sorted(every - started)))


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
    every = {**cores, **others}
    db = {'json': {}, 'rbf': {}, 'mra': {}, 'games': {}, 'archives': {}, 'folders': {}, 'seen': set()}
    waiting = []
    if channel['form'] == 'files':      # why: db/README.md, "Two files or one zip"
        every = {n: c if 'member' in c else {k: v for k, v in c.items() if k not in ('zip', 'zip_sha256')} for n, c in every.items()}
    with tempfile.TemporaryDirectory() as scratch, concurrent.futures.ThreadPoolExecutor(8) as pool:
        cache = a.cache or scratch
        os.makedirs(cache, exist_ok=True)
        zips = {}
        for name, core in sorted(every.items()):
            jobs = {what: pool.submit(fetch, *source, cache) for what, source in downloads(name, core).items()}
            waiting.append((name, core, jobs))
        arcade = {n: c for n, c in every.items() if c['folder'] == '_Arcade/cores'}
        for name, found in zip(arcade, pool.map(mra_zips, arcade, arcade.values(), [cache] * len(arcade))):
            for url, want in found.items():     # several cores may share a release and its zip
                zips.setdefault(url, (pool.submit(fetch, url, want, cache), {}))[1][arcade[name]['file'][:-9].lower()] = name
        for name, core, jobs in waiting:
            add_core(db, name, core, {what: job.result() for what, job in jobs.items()}, channel['hps_io_hash'])
        add_games(db, zips)
        text = notices.make(every, cache, pool)
        main_txt = None
        if 'main' in channel:
            main_txt, newest = main_list.make(channel['main'])
            main_list.check_newest(newest, cache)
    note = {notices.NAME: {'hash': md5(text), 'size': len(text), 'url': '%snotices/%s.txt' % (PAGES, md5(text)),
                           'tmp': notices.NAME + IN_PROGRESS, 'tags': ['notices']}}
    # The .json files first: they are fetched in this order, and a .rbf without its .json does not run.
    out = {'v': 1, 'db_id': DB_ID, 'timestamp': a.timestamp, 'files': {**db['json'], **db['rbf'], **db['mra'], **note}, 'folders': db['folders']}
    if db['archives']:
        out['archives'] = db['archives']
    # The last databases of older generations stay at their addresses, for the cards that need them.
    old, files = os.path.join(HERE, 'old'), {'games/%s.mra' % name: data for name, data in db['games'].items()}
    files['notices/%s.txt' % md5(text)] = text
    for name, data in files.items():
        os.makedirs(os.path.dirname(os.path.join(a.site, name)), exist_ok=True)
        with open(os.path.join(a.site, name), 'wb') as f:
            f.write(data)
    for part in ('games', 'notices'):
        if os.path.isdir(os.path.join(old, part)):
            shutil.copytree(os.path.join(old, part), os.path.join(a.site, part), dirs_exist_ok=True)
    for name in sorted(set(os.listdir(old)) - {'games', 'notices'}) if os.path.isdir(old) else []:
        g = re.fullmatch(r'g([0-9]+)\.(json|txt)', name)
        if not g or int(g[1]) >= generation:
            die('db/old/%s: not an older generation' % name)
        if g[2] == 'json':
            with open(os.path.join(old, name)) as f:
                lost = [p for p, e in json.load(f)['files'].items() if e['url'].startswith(PAGES)
                        and not os.path.isfile(os.path.join(a.site, e['url'][len(PAGES):]))]
            if lost:
                die('db/old/%s: %d files are not in db/old, the first is %s' % (name, len(lost), lost[0]))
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
    print('gen-db: g%d: %d cores, %d games, Main %s' % (generation, len(every), len(db['mra']), (main_txt or 'none').split()[0]))


main()
