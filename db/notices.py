#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The card's THIRD-PARTY-NOTICES.txt: whose work Main, the cores and the filters are. gen-db.py publishes it.

db/notices/ and the NOTICES.txt of releases, one after another, as on a new card (db/README.md, "Notices").
usage: notices.py BUILDROOT_MISTER     copy the parts of db/notices/ from there"""
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from release import PORTS, base_url, die, fetch, read_sums  # noqa: E402

NAME = 'THIRD-PARTY-NOTICES.txt'
FILE = re.compile(r'(?m)^  file:     (.+)_[0-9]{8}\.rbf$')



def copy(tree):
    """The parts, under the names that the packages give them on the card."""
    parts = {'00-head.txt': tree + '/board/mister/de25nano/notices-head.txt'}
    for mk in glob.glob(tree + '/package/*/*.mk'):
        with open(mk, encoding='utf-8') as f:
            found = re.findall(r'_PKGDIR\)/(\S+\.txt) \$\(BINARIES_DIR\)/de25-notices/(\S+\.txt)', f.read())
        parts.update((name, os.path.join(os.path.dirname(mk), source)) for source, name in found)
    where = os.path.join(HERE, 'notices')
    if len(parts) < 5:
        die(tree + ' has not the parts of the notices')
    for name in set(os.listdir(where)) - set(parts):
        os.remove(os.path.join(where, name))
    for name, source in parts.items():
        with open(source, 'rb') as f, open(os.path.join(where, name), 'wb') as g:
            g.write(f.read())
    print('notices: ' + ' '.join(sorted(parts)))


def core_part(text, cores):
    """The cores' notices, for the versions that the database has."""
    head, *entries = re.split(r'\n\n(?=\S[^\n]*\n  file: )', text.rstrip('\n'))
    here = {'%s/%s' % (c['folder'], c['file'][:-9]): (n, c) for n, c in cores.items()}
    out = [head]
    for entry in entries:
        name, core = here.pop(FILE.search(entry)[1], (None, None))
        if not core:
            continue
        new = {'file': '%s/%s.rbf' % (core['folder'], core['file']),
               'source': 'https://github.com/%s/releases/tag/%s' % (core.get('repo', PORTS), core['tag'])}
        port = os.path.join(HERE, '..', 'cores', name, 'port.json')
        if os.path.isfile(port):
            with open(port) as f:
                up = json.load(f)['upstream']
            new['original'] = '/'.join(x for x in (up['url'], 'tree', up['commit'], up.get('folder')) if x)
        for key, value in new.items():
            entry, n = re.subn(r'(?m)^  %-10s.*$' % (key + ':'), lambda _: '  %-10s%s' % (key + ':', value), entry)
            if n != 1:
                die('db/notices/30-cores.txt: %s has %d lines "%s:"' % (name, n, key))
        out.append(entry)
    if here:
        die('db/notices/30-cores.txt has no notice for ' + ', '.join(sorted(n for n, _ in here.values())))
    return '\n\n'.join(out)


def make(cores, cache, pool):
    parts = {}
    for name in os.listdir(os.path.join(HERE, 'notices')):
        with open(os.path.join(HERE, 'notices', name), encoding='utf-8') as f:
            parts[name] = f.read()
    parts['30-cores.txt'] = core_part(parts['30-cores.txt'], cores)

    bases = {c['tag']: base_url(n, c) for n, c in cores.items() if 'member' not in c}
    for (tag, base), sums in zip(bases.items(), pool.map(lambda b: read_sums(b[1], b[0], cache), bases.items())):
        if 'NOTICES.txt' in sums:
            short = re.sub('^de25-|-[0-9]{8}$', '', tag)
            parts['35-%s.txt' % short] = fetch(base + 'NOTICES.txt', sums['NOTICES.txt'], cache).decode()
    return '\n'.join(parts[n].rstrip('\n') + '\n' for n in sorted(parts)).encode()


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    copy(sys.argv[1])
