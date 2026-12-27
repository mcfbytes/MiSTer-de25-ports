#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Judges the logs of tb/de25/coco_lint.sh: every message about a net, a driver, a width, a latch or an open input in the
# core's files fails unless coco_lint.allow names it. usage: coco_lint_check.py LOGDIR OUTDIR ALLOW
import re, sys
D, O, allowf = sys.argv[1:4]
allow = {}
for l in open(allowf):
    if l.strip() and l[0] != '#':
        code, f, name, why = [x.strip() for x in l.split('|')]
        assert why; allow[code, f, name] = 0
fails, kinds, seen = [], {}, set()
def core(f): return f == 'CoCo2.sv' or f.startswith(('rtl/', 'de25/rtl/'))
def judge(code, f, name, text):
    kinds[code] = kinds.get(code, 0) + 1
    if (code, f, name) in allow: allow[code, f, name] += 1
    elif (code, f, name) not in seen: seen.add((code, f, name)); fails.append('%s %s %s: %s' % (code, f, name, text[:190]))
BAD = ('IMPLICIT', 'IMPLICITSTATIC', 'PINNOTFOUND', 'UNDRIVEN', 'MULTIDRIVEN', 'LATCH', 'BLKANDNBLK', 'SELRANGE', 'PROCASSWIRE', 'USEBEFOREDECL',
       'CASEOVERLAP', 'ASCRANGE', 'WIDTHXZEXPAND', 'ALWCOMBORDER', 'UNOPTFLAT', 'PINMISSING', 'WIDTHTRUNC', 'WIDTHEXPAND')
def clean(f):   # a planted copy has the original's path below its own directory
    f = f.replace(D + '/', '').replace(O + '/', '')
    return f
v = open(D + '/verilator.log', errors='replace').read().splitlines()
n = 0
for i, l in enumerate(v):
    m = re.match(r'%(Warning|Error)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    n += 1
    kind, tag, f, ln, text = m.groups(); f = clean(f or '')
    if kind == 'Error': fails.append('verilator ' + l[:220]); continue
    if tag not in BAD or not core(f): continue
    if tag == 'PINMISSING':
        port = next((x for x in v[i + 1:i + 8] if re.match(r'\s*\d+ \|\s*(input|output|inout)\b', x)), '')
        if re.match(r'\s*\d+ \|\s*output\b', port): continue
    # `if (vector)` tests all bits; a sum of narrower terms is not cut; a constant or net wider than needed is not either
    if tag == 'WIDTHTRUNC' and text.startswith('Logical operator'): continue
    if tag == 'WIDTHEXPAND' and not text.startswith('Output port'): continue
    names = re.findall(r"'([^']+)'", text)
    port = re.match(r"(?:Input|Output) port connection '(\w+)'.*'s \w+ '(\w+)'", text)
    judge(tag, f, port.group(2) if port else names[-1].split('.')[-1] if names else '-', '%s: %s' % (ln, text))
if n < 100: fails.append('verilator wrote %d messages: was the design read?' % n)
s = open(D + '/slang.log', errors='replace').read()
if not re.search(r'^Build (succeeded|failed)', s, re.M): fails.append('slang did not finish: ' + s[-300:])
for l in s.splitlines():
    if ' ERROR: ' not in l: continue
    m = re.match(r"(\S+?):\d+(?::\d+)?: ERROR: (?:.*'(\w+)')?", l); f = clean(m.group(1)) if m else ''
    judge('slang', f.split('/', 3)[-1] if f.startswith('../') else f, (m and m.group(2)) or '-', l.replace(O + '/', ''))
y = open(D + '/yosys.log', errors='replace').read()
m = re.search(r'^Found and reported (\d+) problems', y, re.M)
if not m: fails.append('yosys did not reach its check: ' + y[-300:])
for l in y.splitlines():
    if ' ERROR: ' in l or l.startswith('ERROR'): fails.append('yosys ' + l[:220]); continue
    if not re.search(r'onflicting|no driver|logic loop', l): continue
    x = re.search(r'(?:for|Wire|Drivers conflicting with a constant \S+ driver:|wire) \\?(\S+?)\.\\?(\S+)', l)
    k = (x.group(1).split('$')[0].lstrip('\\'), x.group(2).split('.')[-1].strip('\\:')) if x else ('-', '-')
    judge('yosys', k[0], k[1], l.strip())
for k, c in allow.items():
    if not c: fails.append('stale allowance: %s | %s | %s' % k)
for f in fails: print('FAIL ' + f)
print('verilator %d messages, yosys %s; judged: %s; %d allowed, %d failures' % (n, m.group(1) if m else '-', kinds, sum(allow.values()), len(fails)))
sys.exit(1 if fails else 0)
