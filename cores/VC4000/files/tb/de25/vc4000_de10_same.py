#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 build of this core against the upstream commit the port was cut from, without a simulator:
#   1  no file of rtl/ or of the DE10 project (files.qip, vc4000*, less vc4000.sv) differs
#   2  vc4000.sv, preprocessed with MISTER_DE25 undefined, is upstream's token stream; with it defined, it is not
# sys/ is the framework's and is not compared (its own check is tb/offstate.sh).
# usage: python3 -I tb/de25/vc4000_de10_same.py [BASE]
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASE = sys.argv[1] if len(sys.argv) > 1 else '2d12fc0'
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
fails = 0


def git(*a):
    return subprocess.run(('git', '-C', ROOT) + a, check=True, stdout=subprocess.PIPE).stdout.decode('utf-8', 'replace')


def check(ok, msg):
    global fails
    fails += not ok
    print(('ok   ' if ok else 'FAIL ') + msg)


def cond(text, defs):
    # the text left by `ifdef/`ifndef/`elsif/`else/`endif under the names DEFS; no other directive is expanded
    out, stack, live = [], [], True
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)', l)
        if not m:
            if re.search(r'`(ifdef|ifndef|elsif|else|endif)\b', re.sub(r'//.*', '', l)):
                sys.exit('FAIL vc4000_de10_same: a directive inside a line: ' + l)
            if live:
                out.append(l)
            continue
        d, n = m.groups()
        if d in ('ifdef', 'ifndef'):
            c = (n in defs) == (d == 'ifdef')
            stack.append([live, c])
            live = live and c
        elif d == 'elsif':
            c = not stack[-1][1] and n in defs
            stack[-1][1] |= c
            live = stack[-1][0] and c
        elif d == 'else':
            live = stack[-1][0] and not stack[-1][1]
            stack[-1][1] = True
        else:
            live = stack.pop()[0]
    if stack:
        sys.exit('FAIL vc4000_de10_same: `ifdef without `endif')
    return '\n'.join(out)


def tokens(text):
    return [t for t in TOK.findall(text) if not t.startswith(('//', '/*'))]


def read(p):
    with open(os.path.join(ROOT, p), encoding='utf-8', errors='replace', newline='') as fh:
        return fh.read()


names = git('ls-tree', '-r', '--name-only', BASE).split('\n')
same = [f for f in names if f.startswith('rtl/') or f == 'files.qip' or (f.startswith('vc4000') and f != 'vc4000.sv')]
diff = git('diff', '--name-only', BASE, '--', *same).split()
check(not diff and len(same) > 10, '%d files of rtl/ and the DE10 project are upstream\'s: %s' % (len(same), diff or 'none differs'))

cur, old = read('vc4000.sv'), git('show', BASE + ':vc4000.sv')
used = set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + old)) - {'MISTER_DE25'}
for defs in (set(), used):
    a, b = tokens(cond(cur, defs)), tokens(cond(old, defs))
    check(a == b, 'vc4000.sv [%s]: %d tokens, upstream %d' % (' '.join(sorted(defs)) or 'no macro', len(a), len(b)))
check(tokens(cond(cur, {'MISTER_DE25'})) != tokens(cond(old, set())), 'the control: MISTER_DE25 changes the text')

print('vc4000_de10_same: ' + ('PASS' if not fails else 'FAIL (%d)' % fails))
sys.exit(1 if fails else 0)
