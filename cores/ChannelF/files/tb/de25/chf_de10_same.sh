#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's DE10 text against upstream's BASE: tokens of channel_f.sv, bytes of the rest (de25/NOTES.md, "Checks").
# usage: tb/de25/chf_de10_same.sh [BASE]   (default 173e094)   Needs git and python3 only.
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-173e094}" <<'PYEOF'
import itertools, os, re, subprocess, sys

BASE = sys.argv[1]
EDITED = ['channel_f.sv']
ADDED_TO = ['.gitignore', 'README.md']      # text appended for the DE25: the base's text stays as the start
fails = checks = 0

def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
        print('FAIL ' + msg)

def base(f):
    return subprocess.run(['git', 'show', BASE + ':' + f], check=True, stdout=subprocess.PIPE).stdout

TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[01bodhxzBODHXZ]\w*|\n|\S', re.S)

def tokens(text, defs):
    # TEXT's tokens with its `ifdef/`ifndef/`elsif/`else/`endif lines resolved against DEFS; comments dropped
    out, stack, live, it = [], [], True, iter([t for t in TOK.findall(text) if t != '\n' and t[:2] not in ('//', '/*')])
    for t in it:
        if t in ('`ifdef', '`ifndef'):
            c = (next(it) in defs) == (t == '`ifdef')
            stack.append((live, c))
            live = live and c
        elif t == '`elsif':
            up, taken = stack.pop()
            c = next(it) in defs and not taken
            stack.append((up, taken or c))
            live = up and c
        elif t == '`else':
            up, taken = stack.pop()
            stack.append((up, True))
            live = up and not taken
        elif t == '`endif':
            live = stack.pop()[0]
        elif live:
            out.append(t)
    if stack:
        raise SystemExit('FAIL an `ifdef without its `endif')
    return out

names = subprocess.run(['git', 'ls-tree', '-r', '--name-only', BASE], check=True, stdout=subprocess.PIPE,
                       text=True).stdout.split('\n')
names = [n for n in names if n and not n.startswith(('sys/', 'releases/'))]
vhd = 0
for f in names:
    if not os.path.isfile(f):
        check(False, '%s: gone' % f)
        continue
    now = open(f, 'rb').read()
    if f in ADDED_TO:
        check(now.startswith(base(f).rstrip(b'\n')), '%s: the base\'s text is not its start' % f)
    elif f not in EDITED:
        check(now == base(f), '%s: differs from %s' % (f, BASE))
        vhd += f.endswith(('.vhd', '.vhdl'))
print('%d files of %s outside sys/ and releases/, %d VHDL files the same byte for byte' % (len(names), BASE, vhd))
for f in EDITED:
    cur, old = open(f).read(), base(f).decode()
    ms = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + old)) - {'MISTER_DE25'})
    sets = [c for n in range(len(ms) + 1) for c in itertools.combinations(ms, n)]
    for s in sets:
        a, b = tokens(cur, set(s)), tokens(old, set(s))
        n = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        check(a == b, '%s [%s]: token %d: ... %s ... base: ... %s ...' %
              (f, ' '.join(s) or 'no macro', n, ' '.join(a[max(0, n - 6):n + 6]), ' '.join(b[max(0, n - 6):n + 6])))
    a = tokens(cur, {'MISTER_DE25'})
    check(a != tokens(cur, set()), '%s: MISTER_DE25 changes nothing' % f)
    print('%s: %d macro set%s, %d tokens; with MISTER_DE25 %d' %
          (f, len(sets), '' if len(sets) == 1 else 's', len(tokens(cur, set())), len(a)))
print('chf_de10_same: %s, %d checks, %d failed' % ('FAILED' if fails else 'PASSED', checks, fails))
sys.exit(1 if fails else 0)
PYEOF
