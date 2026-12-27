#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The 3DO core's DE10 text: every source file this branch changed outside sys/, de25/ and tb/, preprocessed with
# MISTER_DE25 undefined, must equal the base's line for line (blank lines aside), under every macro set built from the
# names either revision tests: none, each alone, all, all but each. No other upstream file may change. sys/ is the
# framework's (tb/de25/de10_same.sh). The preprocessor is the Python below; it knows conditionals, not macro expansion.
# usage: tb/de25/p3do_de10_same.sh [BASE]   (default 2cf0583, the upstream commit of this port)   needs git, python3
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-2cf0583}" <<'EOF'
import re, subprocess, sys
BASE = sys.argv[1]
def git(*a): return subprocess.run(['git', *a], stdout=subprocess.PIPE, check=True).stdout.decode('latin1')
def pp(text, defs):
    defs = set(defs); out = []; st = []
    for l in text.split('\n'):
        l = l.rstrip('\r')
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w*)', l)
        d, w = m.groups() if m else ('', '')
        if d in ('ifdef', 'ifndef'): v = (w in defs) == (d == 'ifdef'); st.append([v, v])
        elif d == 'elsif': v = not st[-1][0] and w in defs; st[-1] = [st[-1][0] or v, v]
        elif d == 'else': st[-1] = [True, not st[-1][0]]
        elif d == 'endif': st.pop()
        elif all(a for _, a in st):
            if d == 'define': defs.add(w)
            if d == 'undef': defs.discard(w)
            if l.strip(): out.append(l)
    if st: sys.exit('FAIL unbalanced `ifdef')
    return out
OURS = (':!sys', ':!de25', ':!tb', ':!docs')
fails = checks = 0
gone = git('diff', '--name-only', '--diff-filter=DRT', BASE, '--', *OURS).split('\n')[:-1]
mod = git('diff', '--name-only', '--diff-filter=M', BASE, '--', *OURS).split('\n')[:-1]
other = [f for f in mod if not f.endswith(('.v', '.sv', '.vh')) and f not in ('.gitignore', 'README.md', 'Readme.md', 'ReadMe.md')]
if gone or other: fails += 1; print('FAIL upstream files removed or changed:', gone + other)
for f in [f for f in mod if f.endswith(('.v', '.sv', '.vh'))]:
    old = git('show', BASE + ':' + f); new = open(f, encoding='latin1', newline='').read()
    names = sorted({n for t in (old, new) for n in re.findall(r'^\s*`(?:ifdef|ifndef|elsif)\s+(\w+)', t, re.M)} - {'MISTER_DE25'})
    sets = [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]
    bad = 0
    for s in sets:
        checks += 1; a, b = pp(old, s), pp(new, s)
        if a != b:
            bad += 1; fails += 1
            print('FAIL %s [%s]: %r' % (f, ' '.join(s), next((x for x in zip(a, b) if x[0] != x[1]), (len(a), len(b)))))
    checks += 1                         # the control: the DE25 text is live
    if pp(new, names + ['MISTER_DE25']) == pp(new, names): bad += 1; fails += 1; print('FAIL %s: MISTER_DE25 changes nothing' % f)
    if not bad: print('ok   %s: the base\'s text under %d macro sets' % (f, len(sets)))
print('%s p3do_de10_same: %d checks, %d failures (base %s)' % ('FAIL' if fails or not checks else 'PASS', checks, fails, BASE))
sys.exit(1 if fails or not checks else 0)
EOF
