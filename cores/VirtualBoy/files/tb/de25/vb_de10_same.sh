#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Virtual Boy core's DE10 text: every Verilog file this branch changed outside de25/, sys/ and tb/ is compared with
# the base, its conditional directives applied with MISTER_DE25 undefined, under every macro set built from the names
# either revision tests: none, each alone, all, and all but each. The token streams (comments and white space aside)
# must be equal; other macros are compared as text, which is stricter than after their expansion. sys/ is the
# framework's (tb/offstate.sh, tb/de25/de10_same.sh). The control: with MISTER_DE25 a changed file must differ.
# It also holds the two DE10 files that de25/rtl/ replaces to the text the replacements were written from.
# No simulator is needed: python3 and git only.
# usage: tb/de25/vb_de10_same.sh [BASE]   (default d0baa2f, upstream, the commit the branch was cut from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-d0baa2f}" <<'PYEOF'
import re, subprocess, sys
BASE = sys.argv[1]
def git(*a):
    return subprocess.run(['git'] + list(a), check=True, stdout=subprocess.PIPE).stdout.decode(errors='replace')
checks = fails = 0
def check(ok, msg):
    global checks, fails
    checks += 1
    if not ok:
        fails += 1; print('FAIL ' + msg)
    return ok
STR = r'"(?:\\.|[^"\\\n])*"'
COMMENT = re.compile(STR + r'|//[^\n]*|/\*.*?\*/', re.S)
TOK = re.compile(STR + r'|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S')
def tokens(text, defs):
    text = COMMENT.sub(lambda m: m.group(0) if m.group(0)[0] == '"' else ' ', text)
    toks, out, stack, live, i = TOK.findall(text), [], [], True, 0
    while i < len(toks):
        t = toks[i]
        if t in ('`ifdef', '`ifndef', '`elsif'):
            i += 1
            yes = (toks[i] in defs) != (t == '`ifndef')
            if t == '`elsif':
                parent, taken = stack.pop(); yes = yes and not taken
            else:
                parent, taken = live, False
            stack.append((parent, taken or yes)); live = parent and yes
        elif t == '`else':
            parent, taken = stack.pop(); stack.append((parent, True)); live = parent and not taken
        elif t == '`endif':
            live = stack.pop()[0]
        elif live:
            out.append(t)
        i += 1
    if stack: raise ValueError('`ifdef without `endif')
    return out
files = git('diff', '--name-only', BASE, '--', '*.v', '*.sv', '*.vh', '*.svh', ':!de25', ':!sys', ':!tb').split()
check(files, 'no core file differs from %s' % BASE)
for f in files:
    cur, base = open(f, errors='replace').read(), git('show', '%s:%s' % (BASE, f))
    names = set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + base)) - {'MISTER_DE25'}
    for t in (cur, base):
        check(not re.search(r'`(define|undef)\s+(%s)\b' % '|'.join(sorted(names | {'MISTER_DE25'})), t), '%s defines a macro it tests' % f)
    names = sorted(names)
    sets = [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]
    good = 0
    for s in sets:
        a, b = tokens(cur, set(s)), tokens(base, set(s))
        n = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        good += check(a == b, '%s [%s]: token %d differs: %s | base: %s' % (f, ' '.join(s) or 'no macro', n, ' '.join(a[max(0, n-6):n+6]), ' '.join(b[max(0, n-6):n+6])))
    live = check(tokens(cur, set(names) | {'MISTER_DE25'}) != tokens(cur, set(names)), '%s: the same with MISTER_DE25 (its edits are not live)' % f)
    print('%s %s: the base\'s tokens under %d of %d macro sets%s' % ('ok  ' if good == len(sets) and live else 'FAIL', f, good, len(sets), ', differs with MISTER_DE25' if live else ''))
for f, by, blob in (('rtl/Mem/sdram.sv', 'de25/rtl/sdram_a5.sv', 'cec0b759a74ff9045e90eb8b09553a0791119eab'),
                    ('rtl/Mem/cache_ram.v', 'de25/rtl/cache_ram_a5.sv', '440fb36e290a467263eb2dc336213e18e04c6f37')):
    if check(git('hash-object', f).strip() == blob, '%s changed since %s was written from it: compare the two, then update the hash here' % (f, by)):
        print('ok   %s: the text %s was written from' % (f, by))
print('%s: vb_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF
