#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Gamate core's DE10 text: with MISTER_DE25 undefined, every Verilog file this branch changed outside de25/, sys/,
# docs/ and tb/ must give the base's token stream (comments and whitespace aside). Only the MISTER_DE25 conditionals are
# resolved; every other directive is a token on both sides, so the result holds under every other macro set.
# Files the DE10 project reads and this branch deleted, or changed without being Verilog, are listed: only files.qip may be, in one path.
# The controls: a changed file differs from itself with MISTER_DE25 defined, and a planted edit is seen.
# usage: tb/de25/gamate_de10_same.sh [BASE]   (default 8966eaa, upstream, the commit the branch was cut from). python3, git.
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-8966eaa}" <<'PYEOF'
import re, subprocess, sys
BASE = sys.argv[1]
OTHER = {'files.qip', 'README.md', 'Readme.md', '.gitignore'}   # not HDL
QIP = ('rtl/T65/T65.qip', 'rtl/t65/t65.qip')   # the one path port-check.py --pre refuses (de25/NOTES.md)
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)

def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout.decode(errors='replace')

def tokens(s):
    return [t for t in TOK.findall(s) if t[:2] not in ('//', '/*')]

def resolve(toks, defined, where):
    # drops the `ifdef/`ifndef MISTER_DE25 conditionals and their dead arms; any other conditional passes through
    out, stack, i = [], [], 0
    live = lambda: all(s[1] for s in stack if s[0])
    while i < len(toks):
        t = toks[i]
        if t in ('`ifdef', '`ifndef'):
            mine = toks[i + 1] == 'MISTER_DE25'
            if not mine and live(): out += toks[i:i + 2]
            stack.append([mine, not mine or defined == (t == '`ifdef')])
            i += 2; continue
        if t in ('`else', '`endif', '`elsif'):
            mine = stack[-1][0]
            if mine and t == '`elsif': sys.exit('FAIL %s: `elsif on a MISTER_DE25 conditional' % where)
            if t == '`endif': stack.pop()
            elif mine: stack[-1][1] = not stack[-1][1]
            if mine: i += 1; continue
        if live(): out.append(t)
        i += 1
    if stack: sys.exit('FAIL %s: `ifdef without `endif' % where)
    return out

checks = fails = 0
def check(ok, msg):
    global checks, fails
    checks += 1; fails += not ok
    print(('ok   ' if ok else 'FAIL ') + msg)

rows = [l.split('\t') for l in git('diff', '--no-renames', '--name-status', BASE, '--', '.', ':!sys', ':!de25', ':!docs', ':!tb').splitlines()]
for st, f in rows:
    if st == 'A':
        check(f.startswith('Gamate_DE25.') or f == 'COPYING.GPL3', '%s: new, not in the DE10 project' % f); continue
    if f in OTHER:
        if f == 'files.qip':
            check(st == 'M' and git('show', BASE + ':' + f).replace(*QIP) == open(f).read(), 'files.qip: the base\'s but for the letter case of T65\'s path')
        continue
    if st != 'M' or not re.search(r'\.(v|sv|vh)$', f):
        check(False, '%s: %s, not a Verilog file with guarded text' % (f, st)); continue
    base, cur = tokens(git('show', BASE + ':' + f)), tokens(open(f).read())
    off, on = resolve(cur, False, f), resolve(cur, True, f)
    n = next((i for i, (x, y) in enumerate(zip(off, base)) if x != y), min(len(off), len(base)))
    check(off == base, '%s: %d tokens, the base\'s%s' % (f, len(base), '' if off == base else
          '; token %d differs: %s | base: %s' % (n, ' '.join(off[max(0, n-6):n+6]), ' '.join(base[max(0, n-6):n+6]))))
    check(on != base, '%s: differs with MISTER_DE25' % f)
    check(resolve(cur + ['x'], False, f) != base, '%s: a planted token is seen' % f)
print('%s: gamate_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF
