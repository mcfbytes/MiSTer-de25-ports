#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 text against upstream's: with MISTER_DE25 off, every changed Verilog file gives the base's tokens under every set
# of the other macros it tests, and no other DE10 build file differs. No simulator: qfiles.py evaluates the conditionals.

# usage: tb/de25/sv_de10_same.sh [BASE]   (default 1f02b7b, upstream; needs git and python3)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-1f02b7b}" <<'EOF'
import re, subprocess, sys
sys.path.insert(0, 'de25/tools')
import qfiles
BASE = sys.argv[1]
def git(*a): return subprocess.run(('git',) + a, check=True, stdout=subprocess.PIPE).stdout.decode('latin1')
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S')
COM = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)
def tokens(text, defs):
    text = COM.sub(lambda m: m.group(0) if m.group(0)[0] == '"' else ' ' + '\n' * m.group(0).count('\n'), text)
    keep = [l for l in text.split('\n') if re.match(r'\s*`include\b', l)]
    text = re.sub(r'^(\s*)`include\b', r'\1`INCLUDE', text, flags=re.M)   # preprocess() blanks an `include line
    out = qfiles.preprocess(text, set(defs))
    assert text.count('`INCLUDE') == len(keep)
    return TOK.findall(out)
checks = fails = 0
changed = git('diff', '--name-only', BASE, '--', ':!de25', ':!sys', ':!tb', ':!docs').split('\n')[:-1]
new = set(git('diff', '--name-only', '--diff-filter=A', BASE, '--').split('\n'))
# these are not read by the DE10 build
OK = {'.gitignore', 'COPYING.GPL3', 'Readme.md', 'SuperVision_DE25.qsf', 'SuperVision_DE25.qpf', 'SuperVision_DE25.sdc'}
for f in changed:
    if f in OK: continue
    checks += 1
    if not re.search(r'\.(v|sv|vh)$', f) or f in new:
        fails += 1; print('FAIL %s: a DE10 build file that is not under a macro differs from the base' % f); continue
    cur, base = open(f, encoding='latin1').read(), git('show', '%s:%s' % (BASE, f))
    names = set()
    for t in (cur, base): names |= set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', t))
    names = sorted(names - {'MISTER_DE25'})
    sets = [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]
    bad = 0
    for s in sets:
        checks += 1
        a, b = tokens(cur, s), tokens(base, s)
        if a != b:
            bad += 1; n = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            print('FAIL %s [%s]: ... %s ... base ... %s ...' % (f, ' '.join(s), ' '.join(a[max(0, n-6):n+6]), ' '.join(b[max(0, n-6):n+6])))
    # the control: with MISTER_DE25 the text must differ, or the edits are not live
    checks += 1
    if tokens(cur, names + ['MISTER_DE25']) == tokens(cur, names): bad += 1; print('FAIL %s: identical with MISTER_DE25' % f)
    fails += bad
    print('%s %s: %d macro sets (%s)' % ('ok  ' if not bad else 'FAIL', f, len(sets), ' '.join(names) or 'none'))
print('%s: sv_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)
EOF
