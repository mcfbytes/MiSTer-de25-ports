#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Super Cassette Vision core's DE10 text is upstream's: every source file this branch changed outside de25/, sys/
# and tb/ gives the base's token stream with MISTER_DE25 undefined, under every macro set built from the names either
# revision tests (none, each alone, all, all but each). Comments and whitespace aside. python3 only: conditionals,
# `define, `undef and object macros are resolved here, `include lines are compared as text.
# Then: every changed file differs with MISTER_DE25 (its edits are live), no other DE10 file outside sys/ changed.
# usage: tb/de25/scv_de10_same.sh [BASE]   (default 16e5bf7, the upstream commit this port starts from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-16e5bf7}" <<'PYEOF'
import re, subprocess, sys
BASE = sys.argv[1]
def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout.decode(errors='replace')
SKIP = [':!sys', ':!de25', ':!tb', ':!docs']
OWN = {'.gitignore', 'Readme.md', 'COPYING.GPL3', 'SCV_DE25.qsf', 'SCV_DE25.qpf'}
changed = [f for f in git('diff', '--name-only', BASE, '--', '.', *SKIP).split('\n') if f and f not in OWN]
hdl = [f for f in changed if f.endswith(('.v', '.sv', '.vh', '.svh'))]
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S')
def strip(s):
    return re.sub(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/',
                  lambda m: m.group(0) if m.group(0)[0] == '"' else re.sub(r'[^\n]', ' ', m.group(0)), s, flags=re.S)
def pp(text, defs):
    defs = {d: '1' for d in defs}; out = []; stack = []; live = True
    def expand(toks, seen=()):
        for t in toks:
            n = t[1:] if t[0] == '`' else None
            if n in defs and n not in seen:
                yield from expand(TOK.findall(defs[n]), seen + (n,))
            else:
                yield t
    for l in strip(text).split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w*)(.*)', l)
        if not m:
            if live: out += expand(TOK.findall(l))
            continue
        k, n, rest = m.groups()
        if k == 'define':
            if live: defs[n] = rest.strip()
        elif k == 'undef':
            if live: defs.pop(n, None)
        elif k in ('ifdef', 'ifndef'):
            c = (n in defs) == (k == 'ifdef'); stack.append((c, live)); live = live and c
        elif k == 'elsif':
            taken, par = stack.pop(); c = not taken and n in defs; stack.append((taken or c, par)); live = par and c
        elif k == 'else':
            taken, par = stack.pop(); stack.append((True, par)); live = par and not taken
        else:
            live = stack.pop()[1]
    if stack: raise ValueError('unbalanced `ifdef')
    return out
checks = fails = 0
def check(ok, good, bad):
    global checks, fails
    checks += 1
    if not ok: fails += 1
    if not ok or good: print(('ok   ' + good) if ok else ('FAIL ' + bad))
for f in hdl:
    cur, base = open(f, errors='replace').read(), git('show', '%s:%s' % (BASE, f))
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + base)) - {'MISTER_DE25'})
    sets = [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]
    bad = 0
    for s in sets:
        a, b = pp(cur, s), pp(base, s)
        i = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        check(a == b, '', '%s [%s]: token %d: ... %s ... base: ... %s ...' %
              (f, ' '.join(s) or 'no macro', i, ' '.join(a[max(0, i - 6):i + 6]), ' '.join(b[max(0, i - 6):i + 6])))
        bad += a != b
    if not bad: print('ok   %s: the base\'s token stream under %d macro sets (%s)' % (f, len(sets), ' '.join(names)))
    check(pp(cur, names + ['MISTER_DE25']) != pp(cur, names), '', '%s: identical with MISTER_DE25' % f)
other = [f for f in changed if f not in hdl]
check(not other, 'no other DE10 file changed', 'other DE10 files changed: %s' % ' '.join(other))
check(len(hdl) > 0, '', 'no changed source file found')
print('%s: scv_de10_same %d checks, %d failures (base %s)' % ('PASSED' if not fails else 'FAILED', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF
