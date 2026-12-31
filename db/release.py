#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The files of a core's release, above all the one zip that the update database uses.

  release.py pack CORE DIR            a new release: DIR holds <file>.rbf, <file>.json and the source archive. Writes
                                      <file>.zip, THIRD-PARTY-NOTICES.txt and SHA256SUMS there and the zip's hash into
                                      cores.json
  release.py add-zips OUT [--cache DIR] [CORE...]
                                      published releases without a zip: makes the zips in OUT/<tag>/, writes their hashes
                                      into cores.json and prints the upload commands. It uploads nothing itself

A zip holds <file>.json and <file>.rbf, uncompressed, with fixed times: the same files give the same zip anywhere."""
import argparse
import concurrent.futures
import hashlib
import io
import json
import os
import re
import struct
import sys
import tempfile
import time
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
CORES = os.path.join(HERE, '..', 'cores.json')
PORTS = 'mcfbytes/MiSTer-de25-ports'
NOTICES = 'THIRD-PARTY-NOTICES.txt'      # of LICENSES/; "port export" keeps it
MRAS = re.compile(r'[\w.-]+-MRAs_20[0-9]{6}\.zip', re.A)


def die(text):
    sys.exit('%s: %s' % (os.path.basename(sys.argv[0]), text))


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def write(path, data):
    with open(path + '.part', 'wb') as f:
        f.write(data)
    os.replace(path + '.part', path)


def download(url):
    for attempt in range(1, 5):
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                return r.read()
        except OSError as e:
            if attempt == 4 or getattr(e, 'code', 500) == 404:
                die('%s: %s' % (url, e))
            time.sleep(5 * attempt)


def fetch(url, want, cache):
    """The bytes behind url, which must have this SHA-256; kept in cache under it."""
    kept = os.path.join(cache, want)
    data = read(kept) if os.path.isfile(kept) else download(url)
    if sha256(data) != want:
        die('%s: wrong SHA-256' % url)
    if not os.path.isfile(kept):
        write(kept, data)
    return data


def check_pair(name, rbf_name, rbf, manifest, hps_io_hash):
    """A .rbf must belong to its .json and to the start-up image in the board's flash, or the board refuses it."""
    man = json.loads(manifest)
    gen = man['base_generation']
    if man.get('manifest') != 1 or man['rbf'] != rbf_name or man['rbf_sha256'] != sha256(rbf):
        die('%s: the .json does not describe the .rbf' % name)
    at = struct.unpack_from('<I', rbf, 0x408)[0] + 0x374
    if at != gen['hps_io_hash_offset'] or not rbf[at:at + 32].hex().upper() == gen['hps_io_hash'] == hps_io_hash:
        die('%s: built for another flash image' % name)


def base_url(name, core):
    """Where the files of a core's release are."""
    repo, tag = core.get('repo', PORTS), core['tag']
    if not re.fullmatch(r'[\w.-]+/[\w.-]+', repo, re.A) or not re.fullmatch(r'[\w.-]+', tag, re.A):
        die('%s: bad repository or tag' % name)
    if not re.fullmatch(r'_[A-Z][a-z]+(/cores)?', core['folder']):
        die('%s: bad folder' % name)
    if not re.fullmatch(r'[\w-]+_20[0-9]{6}', core['file'], re.A):
        die('%s: bad file name' % name)
    return 'https://github.com/%s/releases/download/%s/' % (repo, tag)


def make_zip(stem, files):
    """files: {'json': bytes, 'rbf': bytes}. Not compressed: that saves 8 %, and its output depends on the zlib version."""
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED) as z:
        for ext in ('json', 'rbf'):
            info = zipfile.ZipInfo('%s.%s' % (stem, ext), (1980, 1, 1, 0, 0, 0))
            info.create_system, info.external_attr = 3, 0o100644 << 16
            z.writestr(info, files[ext])
    return out.getvalue()


def load():
    with open(CORES) as f:
        cores = json.load(f)
    with open(os.path.join(HERE, 'channel.json')) as f:
        return cores, json.load(f)['hps_io_hash']


def save(cores):
    write(CORES, (json.dumps(cores, indent=1, ensure_ascii=False) + '\n').encode())


def zipped(name, core, files, hps_io_hash):
    """The core's zip, after all checks; its name and hash go into the core's entry."""
    for ext in ('json', 'rbf'):
        if sha256(files[ext]) != core[ext + '_sha256']:
            die('%s: the .%s is not the one in cores.json' % (name, ext))
    check_pair(name, core['file'] + '.rbf', files['rbf'], files['json'], hps_io_hash)
    data = make_zip(core['file'], files)
    core.update(zip=core['file'] + '.zip', zip_sha256=sha256(data))
    return data


def pack(name, folder):
    cores, hps_io_hash = load()
    if name not in cores:
        die('%s has no entry in cores.json' % name)
    core = cores[name]
    base_url(name, core)
    files = {ext: read(os.path.join(folder, '%s.%s' % (core['file'], ext))) for ext in ('json', 'rbf')}
    write(os.path.join(folder, core['file'] + '.zip'), zipped(name, core, files, hps_io_hash))
    names = ['%s%s' % (core['file'], end) for end in ('.zip', '.rbf', '.json', '-source.tar.xz')]
    if core['folder'] == '_Arcade/cores':
        mras = [n for n in os.listdir(folder) if MRAS.fullmatch(n)]
        if len(mras) != 1:
            die('%s: %d zips called <name>-MRAs_<date>.zip in %s; one is needed' % (name, len(mras), folder))
        names += mras
    write(os.path.join(folder, NOTICES), read(os.path.join(HERE, '..', 'LICENSES', NOTICES)))
    names.append(NOTICES)
    sums = ''.join('%s  %s\n' % (sha256(read(os.path.join(folder, n))), n) for n in names)
    write(os.path.join(folder, 'SHA256SUMS'), sums.encode())
    save(cores)
    print('gh release create %s -R %s --draft --prerelease %s' % (
        core['tag'], core.get('repo', PORTS), ' '.join(os.path.join(folder, n) for n in names + ['SHA256SUMS'])))


def releases(repo):
    """{tag: names of its files}"""
    found, page = {}, 1
    while True:
        part = json.loads(download('https://api.github.com/repos/%s/releases?per_page=100&page=%d' % (repo, page)))
        found.update({r['tag_name']: {a['name'] for a in r['assets']} for r in part})
        if len(part) < 100:
            return found
        page += 1


def read_sums(base, tag, cache):
    """{file: SHA-256} of a release, kept in cache."""
    kept = os.path.join(cache, tag + '.SHA256SUMS')
    text = read(kept) if os.path.isfile(kept) else download(base + 'SHA256SUMS')
    if not os.path.isfile(kept):
        with tempfile.NamedTemporaryFile(dir=cache, delete=False) as f:       # several cores may share a release
            f.write(text)
        os.replace(f.name, kept)
    return dict(reversed(line.split()) for line in text.decode().splitlines())


def mra_zips(name, core, cache):
    """{url: sha256} of the zips with an arcade core's MRA files, from its release's SHA256SUMS."""
    base = base_url(name, core)
    sums = read_sums(base, core['tag'], cache)
    if any(sums.get('%s.%s' % (core['file'], ext)) != core[ext + '_sha256'] for ext in ('json', 'rbf')):
        die("%s: the release's SHA256SUMS disagrees" % name)
    found = {base + n: h for n, h in sums.items() if MRAS.fullmatch(n)}
    if not found:
        die('%s: the release has no <name>-MRAs_<date>.zip' % name)
    return found


def add_zips(out, cache, only):
    cores, hps_io_hash = load()
    todo = {n: c for n, c in cores.items() if (not only or n in only)}
    if set(only) - set(todo):
        die('not in cores.json: ' + ' '.join(set(only) - set(todo)))
    published = {repo: releases(repo) for repo in {c.get('repo', PORTS) for c in todo.values()}}

    def one(item):
        name, core = item
        repo = core.get('repo', PORTS)
        url, stem, there = base_url(name, core), core['file'], published[repo].get(core['tag'])
        if there is None:
            die('%s: no release %s' % (name, core['tag']))
        if stem + '.zip' in there:
            return name, None, 0
        files = {ext: fetch('%s%s.%s' % (url, stem, ext), core[ext + '_sha256'], cache) for ext in ('json', 'rbf')}
        sums = dict(reversed(line.split()) for line in download(url + 'SHA256SUMS').decode().splitlines())
        if any(sums.get('%s.%s' % (stem, ext)) != core[ext + '_sha256'] for ext in files):
            die('%s: the release\'s SHA256SUMS disagrees' % name)
        data = zipped(name, core, files, hps_io_hash)
        folder = os.path.join(out, core['tag'])
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, stem + '.zip')
        write(path, data)
        write(path + '.sha256', ('%s  %s.zip\n' % (sha256(data), stem)).encode())
        return name, 'gh release upload %s -R %s %s %s' % (core['tag'], repo, path, path + '.sha256'), len(data)

    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        done = list(pool.map(one, todo.items()))
    save(cores)
    # Two new files a release; without --clobber gh refuses to replace one that is there.
    print('\n'.join(cmd for _, cmd, _ in done if cmd))
    print('# %d zips to upload, %d bytes; %d releases have theirs. Nothing was uploaded.' % (
        sum(1 for d in done if d[1]), sum(d[2] for d in done), sum(1 for d in done if not d[1])), file=sys.stderr)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='what', required=True)
    a = sub.add_parser('pack')
    a.add_argument('core')
    a.add_argument('dir')
    a = sub.add_parser('add-zips')
    a.add_argument('out')
    a.add_argument('--cache')
    a.add_argument('core', nargs='*')
    a = p.parse_args()
    if a.what == 'pack':
        return pack(a.core, a.dir)
    with tempfile.TemporaryDirectory() as scratch:
        os.makedirs(a.cache or scratch, exist_ok=True)
        add_zips(a.out, a.cache or scratch, a.core)


if __name__ == '__main__':
    main()
