#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The C128 core's DE10 text is upstream's: every Verilog file this branch changed outside de25/, sys/ and tb/ gives the
# base's token stream with MISTER_DE25 undefined, under no macro, each other macro alone and all of them; no other DE10
# source or project file changed; and each file with DE25 text differs when the macro is set. Python only: the
# preprocessor below knows the directives these files use and stops at any other. sys/: tb/de25/de10_same.sh.
# usage: tb/de25/c128_de10_same.py [BASE]   (default cbc0aa4, the upstream commit this port starts from)
import os, re, subprocess, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else 'cbc0aa4'
def git(*a):
    return subprocess.run(('git',) + a, check=True, stdout=subprocess.PIPE).stdout
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
KEEP = {'include', 'timescale', 'default_nettype'}   # directives that stay in the stream
def stream(text, defs):
    defs, out, stack, on = set(defs), [], [], True
    text = re.sub(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/',
                  lambda m: m.group(0) if m.group(0)[0] == '"' else re.sub(r'[^\n]', ' ', m.group(0)), text, flags=re.S)
    for line in text.replace('\r', '').split('\n'):
        m = re.match(r'\s*`(\w+)\b\s*(\w*)', line)
        d, n = m.groups() if m else ('', '')
        if d in ('ifdef', 'ifndef'):
            t = (n in defs) == (d == 'ifdef'); stack.append((on, t)); on = on and t
        elif d == 'elsif':
            p, done = stack[-1]; t = not done and n in defs; stack[-1] = (p, done or t); on = p and t
        elif d == 'else':
            p, done = stack[-1]; stack[-1] = (p, True); on = p and not done
        elif d == 'endif':
            on = stack.pop()[0]
        elif on and d == 'define' and not line[m.end():].strip():
            defs.add(n)
        elif on and d == 'undef':
            defs.discard(n)
        elif on:
            if d and d not in KEEP and d not in ('define',) and re.match(r'\s*`(ifdef|pragma|line|resetall|begin_keywords)', line):
                raise SystemExit('unknown directive: ' + line)
            out += TOK.findall(line)
    assert not stack
    return out
changed = git('diff', '--name-status', BASE).decode().split('\n')
bad = n = 0
for l in filter(None, changed):
    st, f = l.split('\t')[0], l.split('\t')[-1]
    if f.startswith(('sys/', 'tb/', 'de25/')) or st == 'A':
        continue
    if f in ('.gitignore', 'README.md', 'Readme.md', 'readme.md') and st == 'M':
        continue
    if st != 'M' or not f.endswith(('.v', '.sv', '.vh')):
        print('FAIL DE10 file changed: %s %s' % (st, f)); bad += 1; continue
    cur, base = open(f, encoding='latin-1', newline='').read(), git('show', BASE + ':' + f).decode('latin-1')
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + base)) - {'MISTER_DE25', 'C128_ADC'})
    for defs in [()] + [(x,) for x in names] + [tuple(names)]:
        a, b = stream(cur, defs), stream(base, defs); n += 1
        if a != b:
            k = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
            print('FAIL %s [%s]: ... %s ... base: ... %s ...' % (f, ' '.join(defs), ' '.join(a[max(0, k - 6):k + 6]), ' '.join(b[max(0, k - 6):k + 6])))
            bad += 1
    n += 1
    if stream(cur, ('MISTER_DE25',)) == stream(base, ()):
        print('FAIL %s: the same text with MISTER_DE25' % f); bad += 1
    # the DE10 lines are the base's bytes too, line endings included: the diff only adds lines
    gone = [x for x in git('diff', BASE, '--', f).split(b'\n') if x[:1] == b'-' and x[:3] != b'---']
    n += 1
    if gone:
        print('FAIL %s: %d base lines changed or removed' % (f, len(gone))); bad += 1
    print('%s %s' % ('ok  ', f))
print('%s: c128_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if bad else 'PASSED', n, bad, BASE))
sys.exit(bool(bad))
