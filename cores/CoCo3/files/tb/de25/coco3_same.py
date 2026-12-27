#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 build's text is upstream's. No simulator: it lists every file this branch changed against the base, and takes
# the `ifdef/`ifndef MISTER_DE25 parts out of each changed core source as a DE10 build does; what is left must be the
# base's file byte for byte (a last line without a line end may have got one). The rest of the changes must be new
# files, the framework's directories, or plain text.
# MISTER_DE25_UART and COCO3_RGB_TEXT_ORDER are this port's own names here: no DE10 project defines them. The control: with MISTER_DE25
# defined, a changed source must read differently.
# usage: tb/de25/coco3_same.py [BASE]   (default 8b8cf72, upstream)
import os, re, subprocess, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else '8b8cf72'
def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout
OURS = (b'MISTER_DE25', b'MISTER_DE25_UART', b'COCO3_RGB_TEXT_ORDER')
def evaluate(text, defs):
    """the text with the conditionals on OURS resolved under DEFS; every other line, other directives too, stays"""
    out, stack = [], []   # an entry per open conditional: None = not ours (kept), else [is this branch live]
    for n, line in enumerate(text.splitlines(keepends=True), 1):
        m = re.match(rb'\s*`(ifdef|ifndef|elsif|else|endif)\b[ \t]*(\w*)', line)
        ours = False
        if m:
            k, name = m.groups()
            if k in (b'ifdef', b'ifndef'):
                ours = name in OURS
                stack.append([(name in defs) == (k == b'ifdef')] if ours else None)
            else:
                if not stack: sys.exit('line %d: unbalanced `%s' % (n, k.decode()))
                ours = stack[-1] is not None
                if ours and k == b'elsif': sys.exit('line %d: `elsif on a name of ours is not handled' % n)
                if ours and k == b'else': stack[-1][0] = not stack[-1][0]
                if k == b'endif': stack.pop()
        if not ours and all(s is None or s[0] for s in stack):
            out.append(line)
    if stack: sys.exit('unbalanced `ifdef')
    return b''.join(out)
fails = 0
def check(ok, msg):
    global fails
    fails += not ok
    print(('ok   ' if ok else 'FAIL ') + msg)
FW = ('sys/', 'de25/', 'docs/', 'tb/', 'COPYING.GPL3')
new, src, text = [], [], []
for l in git('diff', '--name-status', '--no-renames', BASE).decode().splitlines():
    st, f = l.split('\t')
    if f.startswith(FW): continue
    if st == 'A' and f != 'COPYING.GPL3': new.append(f)
    elif st == 'M' and f in ('.gitignore', 'README.md'): text.append(f)
    elif st == 'M' and re.search(r'\.(s?v|vh)$', f): src.append(f)
    else: check(False, '%s %s: the DE10 build reads this file, and it has no guard' % (st, f))
check(all(re.match(r'\w+_DE25\.\w+$', f) for f in new), 'new files outside the framework: ' + ' '.join(new))
print('     text only: ' + ' '.join(text))
for f in src:
    cur, base = open(f, 'rb').read(), git('show', '%s:%s' % (BASE, f))
    check(evaluate(cur, ()).rstrip(b'\n') == base.rstrip(b'\n'), '%s: without MISTER_DE25 it is %s byte for byte (%d lines)' % (f, BASE, base.count(b'\n')))
    check(evaluate(cur, (b'MISTER_DE25', b'MISTER_DE25_UART')) != base, '%s: with MISTER_DE25 it is not' % f)
check(bool(src), '%d core sources changed' % len(src))
print('FAILED: coco3_same' if fails else 'PASSED: coco3_same')
sys.exit(1 if fails else 0)
