#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10-Nano build reads upstream's text: with MISTER_DE25 off, Odyssey2.sv and each file named in GUARDED is
# upstream's token stream, and no other DE10 file has changed. sys/ is not checked here: it is the framework's, copied
# blob for blob, and the framework's own de10_same.sh and offstate.sh run only in the framework repository. No simulator.
# usage: tb/de25/o2_de10_same.sh [BASE]   (default 3ea6a61, the upstream commit the port was cut from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-3ea6a61}" <<'PYEOF'
import re, subprocess, sys
base = sys.argv[1]
git = lambda *a: subprocess.run(('git',) + a, check=True, capture_output=True).stdout.decode()
fails = []
GUARDED = ('rtl/cart/o2_load.sv', 'rtl/o2_system.sv', 'rtl/mcs48/mcs48.sv')
OWN = re.compile(r'(sys|de25|tb|docs)/|Odyssey2_DE25\.(qsf|qpf|sdc)$|Odyssey2\.sv$|README\.md$|\.gitignore$|COPYING|LICENSE')

def off(text):
    # MISTER_DE25 taken as undefined and its branches resolved; every other directive stays in the text
    out, st = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)', l)
        live = all(s is None or s for s in st)
        if m and m.group(1) in ('ifdef', 'ifndef'):
            if m.group(2) == 'MISTER_DE25':
                st.append(m.group(1) == 'ifndef'); continue
            st.append(None)
        elif m and st[-1] is not None:
            assert m.group(1) != 'elsif', 'an elsif in a MISTER_DE25 block'
            if m.group(1) == 'else': st[-1] = not st[-1]
            else: st.pop()
            continue
        elif m and m.group(1) == 'endif': st.pop()
        if live: out.append(l)
    assert not st, 'unbalanced directives'
    return '\n'.join(out)

TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/|\w+|\S', re.S)
toks = lambda t: [x for x in TOK.findall(t) if not x.startswith(('//', '/*'))]
up, here = git('show', base + ':Odyssey2.sv'), open('Odyssey2.sv').read()
a, b = toks(up), toks(off(here))
if a != b:
    i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
    fails.append('Odyssey2.sv, token %d: upstream %s, here %s' % (i, ' '.join(a[i:i+8]), ' '.join(b[i:i+8])))
n = len(b)
for f in GUARDED:
    g, h = toks(git('show', base + ':' + f)), open(f).read()
    if toks(off(h)) != g: fails.append('%s: not upstream\'s text with MISTER_DE25 off' % f)
    if toks(h) == g: fails.append('%s: no MISTER_DE25 text, take it out of GUARDED' % f)
    if toks(off(h.replace('endmodule', 'x endmodule', 1))) == g: fails.append('%s: the planted change was not seen' % f)
    n += len(g)
if toks(here) == a: fails.append('the control: Odyssey2.sv has no MISTER_DE25 text')
bad = here.replace('.HPS_BUS(HPS_BUS)', '.HPS_BUS(HPS_BUz)', 1)
if bad == here or toks(off(bad)) == a: fails.append('the planted change was not seen')
for l in git('diff', '--name-status', '--no-renames', base).splitlines():
    s, f = l.split('\t')
    if not OWN.match(f) and not (s == 'M' and f in GUARDED): fails.append('%s %s: a file of the DE10 build' % (s, f))
for l in fails: print('FAIL ' + l)
print('%s: o2_de10_same, %d tokens of %d files against %s' % ('FAILED' if fails else 'PASSED', n, 1 + len(GUARDED), base))
sys.exit(bool(fails))
PYEOF
