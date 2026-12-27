#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's DE10 text is upstream's: every file this branch changed outside the framework's directories is compared
# with the base. A Verilog file must give the base's token stream (comments and white space aside) with MISTER_DE25
# undefined, under every set of the other macros either revision tests (none, each alone, all, all but each), and a
# different one with it defined. Another changed file must be one of EXTRA. The conditional lines are evaluated here,
# `include and other macros left as they stand on both sides, so no simulator is needed.
# usage: tb/de25/vic20_de10_same.py [BASE]   (default 4386b36, the upstream commit this branch was cut from)
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else '4386b36'
FRAMEWORK = ('sys/', 'de25/', 'docs/', 'tb/', 'COPYING.GPL3')          # compared with the framework, not with the base
EXTRA = ('.gitignore', 'README.md', 'VIC20_DE25.qpf', 'VIC20_DE25.qsf', 'VIC20_DE25.sdc')   # none is read by the DE10 build
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w.]*|\S')
COMMENT = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)


def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout.decode('utf-8')


def nocomment(t):
    return COMMENT.sub(lambda m: m.group(0) if m.group(0)[0] == '"' else ' ' + '\n' * m.group(0).count('\n'), t)


def pre(text, defs):
    defs, out, stack, live = set(defs), [], [], True      # stack: (parent live, a branch was taken)
    for line in nocomment(text).split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w*)(.*)', line)
        if not m:
            if re.search(r'`(ifdef|ifndef|elsif|else|endif)\b', line):
                sys.exit('FAIL a conditional inside a line: ' + line)
            if live:
                out += TOK.findall(line)
            continue
        d, n, rest = m.groups()
        if d in ('ifdef', 'ifndef'):
            on = (n in defs) == (d == 'ifdef')
            stack.append([live, on])
            live = live and on
        elif d in ('elsif', 'else'):
            on = not stack[-1][1] and (d == 'else' or n in defs)
            stack[-1][1] = stack[-1][1] or on
            live = stack[-1][0] and on
        elif d == 'endif':
            live = stack.pop()[0]
            rest = n + rest
        elif live:
            (defs.add if d == 'define' else defs.discard)(n)
            out += TOK.findall(line)
            continue
        if d in ('else', 'endif') and (n if d == 'else' else '') + rest.strip():
            sys.exit('FAIL text after `%s: %s' % (d, line))
    if stack:
        sys.exit('FAIL an open `ifdef')
    return out


bad = sets = 0
changed = [f for f in git('diff', '--name-only', BASE).split('\n') if f]
changed += [f for f in git('ls-files', '--others', '--exclude-standard').split('\n') if f]
for f in sorted(set(changed)):
    if f.startswith(FRAMEWORK):
        continue
    if f in EXTRA:
        print('ok   %s: not read by the DE10 build' % f)
        continue
    if not re.search(r'\.s?vh?$', f) or not os.path.exists(f) or not git('ls-tree', BASE, f):
        bad += 1
        print('FAIL %s: changed, new or gone, and neither Verilog nor expected' % f)
        continue
    with open(f, encoding='utf-8') as fh:
        cur = fh.read()
    old = git('show', '%s:%s' % (BASE, f))
    names = set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + old))
    names = sorted(names - {'MISTER_DE25'})
    tries = [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]
    for s in tries:
        sets += 1
        if pre(cur, s) != pre(old, s):
            bad += 1
            print('FAIL %s [%s]: not the base\'s text' % (f, ' '.join(s) or 'no macro'))
    if pre(cur, names + ['MISTER_DE25']) == pre(cur, names):
        bad += 1
        print('FAIL %s: MISTER_DE25 changes nothing' % f)
    print('done %s: %d macro sets (%s)' % (f, len(tries), ' '.join(names) or 'no other macro'))
print('%s: vic20_de10_same, %d macro sets, %d failures (base %s)' % ('FAILED' if bad else 'PASSED', sets, bad, BASE))
sys.exit(1 if bad else 0)
