#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's DE10 text is upstream's: AdventureVision.sv with its MISTER_DE25 arms left out equals the base line for
# line, and with them it does not; every other core file is the base's, byte for byte (VHDL has no preprocessor).
# sys/ is the framework's: tb/offstate.sh and tb/de25/de10_same.sh show its DE10 text. Python and git only.
# usage: tb/de25/av_de10_same.sh [BASE]   (default aaae279, the upstream commit this port starts from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-aaae279}" <<'EOF'
import difflib, re, subprocess, sys
BASE = sys.argv[1]
def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout
def arm(text, de25):
    # text as the preprocessor reads it for MISTER_DE25 alone; every other conditional stays as it is written
    out, st = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|elsif|endif)\b\s*(\w*)', l)
        if m:
            k, n = m[1], m[2]
            if k in ('ifdef', 'ifndef'):
                st.append(((k == 'ifdef') == de25) if n == 'MISTER_DE25' else None)
                if st[-1] is not None: continue
            elif k == 'elsif' and (n == 'MISTER_DE25' or st[-1] is not None):
                sys.exit('av_de10_same: an `elsif on a MISTER_DE25 guard is not read')
            elif k == 'else' and st[-1] is not None: st[-1] = not st[-1]; continue
            elif k == 'endif' and st.pop() is not None: continue
        if all(s is not False for s in st): out.append(l)
    if st: sys.exit('av_de10_same: an `ifdef without its `endif')
    return '\n'.join(out)
OURS = re.compile(r'(sys|de25|docs|tb)/|AdventureVision_DE25\.|COPYING\.GPL3$|\.gitignore$|Readme\.md$')
base = {f for f in git('ls-tree', '-r', '--name-only', BASE).decode().split('\n') if f and not OURS.match(f) and not f.startswith('releases/')}
mine = {f for f in git('ls-files').decode().split('\n') if f and not OURS.match(f) and not f.startswith('releases/')}
bad = guarded = 0
def fail(m):
    global bad; bad += 1; print('FAIL ' + m)
for f in sorted(base ^ mine):
    fail('%s: only in %s' % (f, 'the base' if f in base else 'this tree'))
for f in sorted(base & mine):
    a, b = open(f, 'rb').read(), git('show', BASE + ':' + f)
    if a == b: continue
    if f != 'AdventureVision.sv': fail('%s: not the base\'s' % f); continue
    a, b = a.decode('latin-1'), b.decode('latin-1')
    if arm(a, False) != b:
        fail('%s: the DE10 text is not the base\'s' % f)
        print('\n'.join(list(difflib.unified_diff(b.split('\n'), arm(a, False).split('\n'), 'base', f, lineterm='', n=0))[:20]))
    elif arm(a, True) == b: fail('%s: its guards change nothing' % f)
    else: guarded += 1
if guarded != 1: fail('AdventureVision.sv has no live MISTER_DE25 text')
print('%s: av_de10_same, %d core files, %d with MISTER_DE25 text, %d failures (base %s)' %
      ('FAILED' if bad else 'PASSED', len(base & mine), guarded, bad, BASE))
sys.exit(1 if bad else 0)
EOF
