#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own sources are upstream's in the DE10 build. No simulator: it lists every file this branch changed against the base, and takes
# the `ifdef/`ifndef MISTER_DE25 parts out of each changed core source as a DE10 build does; what is left must be the
# base's file byte for byte. The rest of the changes must be new files, the framework's directories, or plain text.
# The control: with MISTER_DE25 defined, a changed source must read differently.
# sys/ is the framework's and is NOT upstream's for the DE10 build either; the files of it that changed are printed.
# usage: tb/de25/apple2_same.py [BASE]   (default ffc248a, upstream)
import os, re, subprocess, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else 'ffc248a'
def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout
def evaluate(text, de25):
    """the text with the MISTER_DE25 conditionals resolved; every other line, other directives too, stays as it is"""
    out, stack = [], []   # an entry per open conditional: None = not ours (kept), else [is this branch live]
    for n, line in enumerate(text.splitlines(keepends=True), 1):
        m = re.match(rb'\s*`(ifdef|ifndef|elsif|else|endif)\b[ \t]*(\w*)', line)
        ours = False
        if m:
            k, name = m.groups()
            if k in (b'ifdef', b'ifndef'):
                ours = name == b'MISTER_DE25'
                stack.append([de25 == (k == b'ifdef')] if ours else None)
            else:
                if not stack: sys.exit('line %d: unbalanced `%s' % (n, k.decode()))
                ours = stack[-1] is not None
                if ours and k == b'elsif': sys.exit('line %d: `elsif on MISTER_DE25 is not handled' % n)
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
FW = ('sys/', 'de25/', 'docs/', 'tb/')
new, src, text, shell = [], [], [], []
for l in git('diff', '--name-status', '--no-renames', BASE).decode().splitlines():
    st, f = l.split('\t')
    if f.startswith(FW):
        if f.startswith('sys/') and st != 'A': shell.append(f)
        continue
    if st == 'A': new.append(f)
    elif st == 'M' and f in ('.gitignore', 'README.md'): text.append(f)
    elif st == 'M' and re.search(r'\.(s?v|vh)$', f): src.append(f)
    else: check(False, '%s %s: the DE10 build reads this file, and it has no guard' % (st, f))
check(all(re.match(r'[\w-]+_DE25\.\w+$', f) for f in new), 'new files outside the framework: ' + ' '.join(new))
print('     text only: ' + ' '.join(text))
print('     NOT compared, the framework\'s, and read by the DE10 build too: ' + ' '.join(shell))
for f in src:
    cur, base = open(f, 'rb').read(), git('show', '%s:%s' % (BASE, f))
    check(evaluate(cur, False) == base, '%s: without MISTER_DE25 it is %s byte for byte (%d lines)' % (f, BASE, base.count(b'\n')))
    check(evaluate(cur, True) != base, '%s: with MISTER_DE25 it is not' % f)
check(bool(src), '%d core sources changed' % len(src))
print('FAILED: apple2_same' if fails else 'PASSED: apple2_same')
sys.exit(1 if fails else 0)
