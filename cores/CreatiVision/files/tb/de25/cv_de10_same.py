#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's DE10 text is upstream's: with MISTER_DE25 undefined, each changed file gives the base's tokens under every
# macro set (de25/NOTES.md, "The scripts"). usage: tb/de25/cv_de10_same.py [BASE]
import os
import re
import subprocess
import sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else '6d1b2ff'
NEW = {'CreatiVision_DE25.qsf', 'CreatiVision_DE25.qpf'}    # files of the DE25 build alone
TEXT = {'.gitignore', 'Readme.md', 'COPYING.GPL3'}                          # read by no build
# the one DE10 line that differs: a folder's name in the wrong case (de25/NOTES.md, "Upstream")
QIP = ('rtl/T65/t65.qip', 'rtl/t65/t65.qip')
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S')
COMMENT = re.compile(r'("(?:\\.|[^"\\\n])*")|//[^\n]*|/\*.*?\*/', re.S)
COND = re.compile(r'\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)')


def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout


def strip(text):
    return COMMENT.sub(lambda m: m.group(1) or '\n' * m.group(0).count('\n') or ' ', text)


def stream(text, defs):
    defs, out, stack, live = set(defs), [], [], True        # stack: (a branch taken, the parent live)
    for line in strip(text).split('\n'):
        m = COND.match(line)
        if m:
            k, n = m.groups()
            if k in ('ifdef', 'ifndef'):
                c = (n in defs) == (k == 'ifdef')
                stack.append((c, live))
                live = live and c
            elif k == 'endif':
                live = stack.pop()[1]
            else:
                taken, parent = stack.pop()
                c = not taken and (k == 'else' or n in defs)
                stack.append((taken or c, parent))
                live = parent and c
            continue
        if live:
            d = re.match(r'\s*`(define|undef)\s+(\w+)', line)
            if d:
                (defs.add if d.group(1) == 'define' else defs.discard)(d.group(2))
            out += TOK.findall(line)
    if stack:
        sys.exit('cv_de10_same: unbalanced `ifdef')
    return out


bad = checks = 0
for f in git('diff', '--name-only', BASE, '--', '.', ':!de25', ':!sys', ':!docs', ':!tb').decode().split('\n'):
    if not f or f in NEW or f in TEXT:
        continue
    checks += 1
    base = git('show', '%s:%s' % (BASE, f)).decode('utf-8')
    mine = open(f, encoding='utf-8', newline='').read()
    if f == 'files.qip':
        ok = mine == base.replace(*QIP) and base.count(QIP[0]) == 1
        print('%s files.qip: the base with %s written %s' % (('ok  ' if ok else 'FAIL',) + QIP))
        bad += not ok
        continue
    if not f.endswith(('.v', '.sv', '.vh')):
        print('FAIL %s: changed, and VHDL or project text has no `ifdef' % f)
        bad += 1
        continue
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', strip(mine) + strip(base))) - {'MISTER_DE25'})
    sets = [[]] + [[n] for n in names] + ([names] if len(names) > 1 else []) + \
           ([[m for m in names if m != n] for n in names] if len(names) > 2 else [])
    wrong = [s for s in sets if stream(mine, s) != stream(base, s)]
    checks += len(sets)
    live = stream(mine, names + ['MISTER_DE25']) != stream(mine, names)
    print('%s %s: the base\'s tokens under %d of %d macro sets; %s with MISTER_DE25' %
          ('ok  ' if not wrong and live else 'FAIL', f, len(sets) - len(wrong), len(sets),
           'differs' if live else 'THE SAME'))
    for s in wrong[:1]:
        a, b = stream(mine, s), stream(base, s)
        i = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        print('     with %s, token %d: ... %s ... base: ... %s ...' % (s, i, ' '.join(a[i-5:i+5]), ' '.join(b[i-5:i+5])))
    bad += bool(wrong) or not live
print('%s: cv_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if bad else 'PASSED', checks, bad, BASE))
sys.exit(1 if bad else 0)
