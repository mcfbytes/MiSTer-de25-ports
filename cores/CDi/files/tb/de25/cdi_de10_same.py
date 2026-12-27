#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 text of the CD-i core is upstream's: every file outside the port's own directories, preprocessed without
# MISTER_DE25, has the same tokens as at the base commit, under every set of the other macros it tests. No simulator.
"""usage: tb/de25/cdi_de10_same.py [BASE]   (BASE: the upstream commit the port starts from)
Changed files outside OWN are compared; a changed file that is not Verilog must be byte for byte the base's, but for
the files in ALLOW. A new file outside OWN is an error."""
import itertools
import os
import re
import subprocess
import sys

BASE = sys.argv[1] if len(sys.argv) > 1 else '5f4cc9e'
OWN = ('de25/', 'sys/', 'tb/', 'docs/', 'CDi_DE25.', 'COPYING.GPL3')      # the framework's and the port's own files
ALLOW = {'.gitignore', 'README.md'}                                        # text only: no build reads them
os.chdir(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

COMMENT = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)
DIRECTIVE = re.compile(r'^\s*`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w*)')
TOKEN = re.compile(r'"(?:\\.|[^"\\\n])*"|[\w$`\']+|\S')


def git(*a):
    return subprocess.run(('git',) + a, check=True, capture_output=True, text=True, errors='replace').stdout


def clean(text):
    return COMMENT.sub(lambda m: m[0] if m[0][0] == '"' else ' ' + '\n' * m[0].count('\n'), text)


def tested(text):
    return {m[2] for m in map(DIRECTIVE.match, text.split('\n')) if m and m[1] in ('ifdef', 'ifndef', 'elsif')}


def tokens(text, defs):
    defs, out, stack, live = set(defs), [], [], True      # stack: (the parent is live, a branch was taken)
    for line in text.split('\n'):
        m = DIRECTIVE.match(line)
        d = m[1] if m else None
        if d in ('ifdef', 'ifndef'):
            c = (m[2] in defs) == (d == 'ifdef')
            stack.append((live, c))
            live = live and c
        elif d == 'elsif':
            up, done = stack[-1]
            live = up and not done and m[2] in defs
            stack[-1] = (up, done or m[2] in defs)
        elif d == 'else':
            up, done = stack[-1]
            live = up and not done
            stack[-1] = (up, True)
        elif d == 'endif':
            live = stack.pop()[0]
        elif live:
            if d:
                (defs.add if d == 'define' else defs.discard)(m[2])
            out += TOKEN.findall(line)
    if stack:
        raise SystemExit('unbalanced conditionals')
    return out


fails = files = sets = 0
for row in git('diff', '--name-status', '--no-renames', BASE).splitlines():
    kind, path = row.split('\t')
    if path.startswith(OWN) or path in ALLOW:
        continue
    files += 1
    if kind != 'M' or not path.endswith(('.sv', '.v', '.svh', '.vh')):
        print('FAIL %s: %s, not a Verilog file with guarded text' % (path, kind))
        fails += 1
        continue
    old = clean(git('show', '%s:%s' % (BASE, path)))
    with open(path, errors='replace') as fh:
        new = clean(fh.read())
    macros = sorted((tested(old) | tested(new)) - {'MISTER_DE25'})
    for n in range(len(macros) + 1):
        for defs in itertools.combinations(macros, n):
            sets += 1
            if tokens(old, defs) != tokens(new, defs):
                print('FAIL %s with {%s}' % (path, ' '.join(defs)))
                fails += 1
print('%s cdi_de10_same: %d files, %d macro sets, %d failures against %s' %
      ('FAILED' if fails else 'PASS', files, sets, fails, BASE))
sys.exit(1 if fails else 0)
