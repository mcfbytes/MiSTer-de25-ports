#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Atari Lynx core's DE10 text is upstream's: every Verilog file changed outside de25/, sys/ and tb/ gives the
# base's token stream with MISTER_DE25 undefined, under every macro set built from the names either text tests (none,
# each alone, all, all but each), and a different one with it. No other DE10 file outside sys/ changed at all.
# Python only: de25/tools/qfiles.py's preprocess() picks the active text; `include and `define lines are compared
# as text, macro uses by name. usage: tb/de25/lynx_de10_same.sh [BASE]   (default fa30cfc, upstream's)
set -eu
cd "$(dirname "$0")/../.."
BASE=${1:-fa30cfc}
exec python3 -B -I - "$BASE" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
base = sys.argv[1]
git = lambda *a: subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout.decode(errors='replace')
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
def toks(t):
    return [x for x in TOK.findall(t) if not x.startswith(('//', '/*'))]
def active(t, defs):
    # `include and `define lines keep a readable copy of themselves, which preprocess() blanks with a dead branch
    t = re.sub(r'(?m)^(\s*)`(include|define)\b(.*)$', r'\g<0>' + '\n' + r'\1DIRECTIVE_\2 \3', t)
    return toks(qfiles.preprocess(t, set(defs)))
fails = checks = 0
def say(ok, msg):
    global fails, checks
    checks += 1; fails += not ok; print(('ok   ' if ok else 'FAIL ') + msg)
changed = git('diff', '--name-status', '--no-renames', base, '--', ':!sys', ':!tb', ':!de25', ':!docs').split('\n')
changed = [l.split('\t') for l in changed if l]
files = [f for s, f in changed if s != 'A' and re.search(r'\.(v|sv|vh)$', f)]
other = [f for s, f in changed if s != 'A' and f not in files and f not in ('.gitignore', 'README.md')]
say(not other, 'no other DE10 file changed' + (': ' + ' '.join(other) if other else ''))
new = [f for s, f in changed if s == 'A' and not re.search(r'_DE25\.(qsf|qpf|sdc)$|^COPYING\.GPL3$', f)]
say(not new, 'no new file outside de25/, sys/, tb/ and docs/ but the DE25 project\'s' + (': ' + ' '.join(new) if new else ''))
say(bool(files), '%d changed Verilog files' % len(files))
for f in files:
    cur, old = open(f, errors='replace').read(), git('show', '%s:%s' % (base, f))
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + old)) - {'MISTER_DE25'})
    sets = [()] + [(n,) for n in names] + [tuple(names)] + [tuple(m for m in names if m != n) for n in names]
    bad = [s for s in sets if active(cur, s) != active(old, s)]
    for s in bad[:1]:
        a, b = active(cur, s), active(old, s)
        n = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        print('  token %d: ... %s ... base: ... %s ...' % (n, ' '.join(a[max(0, n-6):n+6]), ' '.join(b[max(0, n-6):n+6])))
    say(not bad, '%s: the base\'s token stream under %d of %d macro sets' % (f, len(sets) - len(bad), len(sets)))
    say(active(cur, ('MISTER_DE25',)) != active(cur, ()), '%s: differs with MISTER_DE25' % f)
print('%s: lynx_de10_same, %d checks, %d failures (base %s)' % ('PASSED' if not fails else 'FAILED', checks, fails, base))
sys.exit(fails != 0)
PYEOF
