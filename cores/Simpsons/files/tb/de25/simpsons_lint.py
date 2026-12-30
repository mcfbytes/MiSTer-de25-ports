#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""de25/tools/lint-a5.sh --strict on the project, then on a copy whose `ifdef, `else... each have a line of their own:
the framework's lint reads only directives that start a line. usage: simpsons_lint.py <scratch folder> (from JTFRAME's lint.py)"""
import os, re, shutil, subprocess, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DIRECTIVE = re.compile(r'(`(?:ifdef|ifndef|elsif)\s+\w+|`(?:else|endif)\b)')


def split(text):
    out = []
    for line in text.split('\n'):
        code, sep, note = line.partition('//')
        if DIRECTIVE.search(code) and not re.fullmatch(r'\s*' + DIRECTIVE.pattern + r'\s*', code):
            out.append(DIRECTIVE.sub(r'\n\1\n', code) + '\n' + sep + note)
        else:
            out.append(line)
    return '\n'.join(out)


def lint(prj):
    r = subprocess.run(['sh', 'de25/tools/lint-a5.sh', '--strict'], cwd=prj, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True, env=dict(os.environ, DE25_PROJECT='Simpsons_DE25'))
    print('\n'.join(x[:300] for x in r.stdout.splitlines()
                    if re.search(r'ERROR|Error|Traceback|core finding|lint-a5: (PASS|FAIL|passed|\d)', x)))
    return r.returncode


bad = lint(ROOT)
copy = os.path.join(os.path.abspath(sys.argv[1]), 'Simpsons-split')
if os.path.exists(copy):
    sys.exit('%s is there already' % copy)
shutil.copytree(ROOT, copy, ignore=shutil.ignore_patterns('output_files', '.git', 'out'))
n = 0
for d in ('rtl', 'credits'):
    for base, _, names in os.walk(os.path.join(copy, d)):
        for f in names:
            if re.search(r'\.(s?v|vh|inc)$', f):
                p = os.path.join(base, f)
                with open(p, encoding='utf-8', errors='surrogateescape', newline='') as fh:
                    old = fh.read()
                new = split(old)
                n += new != old
                with open(p, 'w', encoding='utf-8', errors='surrogateescape', newline='') as fh:
                    fh.write(new)
print('%d files with directives in the middle of a line' % n)
bad |= lint(copy)
shutil.rmtree(copy)
sys.exit(bad)
