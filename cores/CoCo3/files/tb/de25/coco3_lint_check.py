#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges the logs of tb/de25/coco3_lint.sh (lint.log, slang.log, yosys.log, loops.log).  usage: coco3_lint_check.py DIR [--list]
tb/de25/coco3_lint.allow names each allowed message: CODE FILE NAME # reason. One that is not needed any more fails too."""
import collections
import os
import re
import sys

O = sys.argv[1]
def read(f): return open(os.path.join(O, f), encoding='utf-8', errors='replace').read()
def home(f):    # a planted copy counts as the file it was made from
    if '/fault/' not in f: return f
    b = f.split('/fault/')[1]
    return next(x for x in open('de25/files_de25.qip').read().split() if os.path.basename(x) == b).replace('../', '')
def core(f): return re.match(r'(CoCo3\.sv|rtl/|de25/rtl/)', f)

allow, bad, used, tally = {}, [], set(), collections.Counter()
for n, l in enumerate(open('tb/de25/coco3_lint.allow'), 1):
    l, _, why = l.partition(' # ')
    if not l.strip() or l.startswith('#'): continue
    if len(l.split()) != 3 or not why.strip(): sys.exit('FAIL coco3_lint.allow:%d: not "CODE FILE NAME # reason"' % n)
    allow[tuple(l.split())] = why.strip()
def judge(code, f, name, text):
    if (code, f, name) in allow: used.add((code, f, name))
    else: bad.append('%s %s %s: %s' % (code, f, name, text))

# Verilator. Not judged: style, and an operand that is extended (the Verilog rule, the same on the DE10); an extended PORT is judged
STYLE = {'SIMILARNAME', 'PROCASSINIT', 'EOFNEWLINE', 'BLKSEQ', 'IMPORTSTAR', 'VARHIDDEN', 'GENUNNAMED', 'TIMESCALEMOD'}
for m in re.finditer(r'^%Warning-(\w+): ([^\s:]+):(\d+):\d+: (.*(?:\n[^%\n].*)*)', read('lint.log'), re.M):
    code, f, line, text = m.group(1), home(m.group(2)), m.group(3), ' '.join(m.group(4).split())
    if not core(f): continue
    tally[code] += 1
    if code in STYLE or code == 'WIDTHEXPAND' and 'port connection' not in text: continue
    if text.startswith('Logical operator'): continue    # a truth test of a vector, not a cut
    if code == 'PINMISSING':    # open outputs are harmless: the message names the port's declaration
        d = re.search(r'([^\s:]+):(\d+):\d+: \.\.\. Location', text)
        if d and re.match(r'\s*output\b', open(d.group(1), errors='replace').read().split('\n')[int(d.group(2)) - 1]): continue
    if code in ('CASEX', 'CASEINCOMPLETE'):
        judge(code, f, '-', '%s: %s' % (line, text)); continue
    q = (re.findall(r"(?:connection|missing pin:|not driven:) '([^']+)'", text) or
         re.findall(r"LHS's (?:VARREF|ARRAYSEL|SEL) '([^']+)'", text) or re.findall(r"'([^']+)'", text))
    judge(code, f, (q[0] if q else '-').split('.')[-1].strip(), '%s: %s' % (line, text))
print('verilator, in the core\'s files: %s' % (', '.join('%s %d' % x for x in sorted(tally.items())) or 'none'))
# slang
log = read('slang.log')
if not re.search(r'^Build (succeeded|failed)', log, re.M): bad.append('slang did not run: ' + log[-300:])
for f, line, text in re.findall(r'^(?:([^\s:]+):(\d+): )?ERROR: (.*)$', log, re.M):
    if text.startswith('Design elaboration failed'): continue
    m = re.match(r"identifier '(\w+)' used before its declaration", text)
    judge('EARLY' if m else 'SLANG', home(f) or '-', m.group(1) if m else '-', '%s: %s' % (line, text))
# yosys
log = read('yosys.log')
if not re.search(r'^Found and reported \d+ problems', log, re.M): bad.append('yosys did not reach its check: ' + log[-600:])
for text in re.findall(r'^(?:Warning: )?((?:Wire .* is used but has no driver|multiple conflicting drivers|Drivers conflicting with a constant|found logic loop|.*ERROR: ).*)$', log, re.M):
    m = re.match(r'multiple conflicting drivers for (\w+)\S*\.\\(\S+)', text) or re.match(r'Wire (\w+)\S*\.\\?(\S+)', text)
    judge('DOUBLE' if text.startswith(('mult', 'Drivers')) else 'NODRIVER' if m else 'YOSYS', m.group(1) if m else '-', m.group(2) if m else '-', text)
log = read('loops.log')
if not re.search(r'^Found and reported \d+ problems', log, re.M): bad.append('yosys did not reach its loop check: ' + log[-600:])
for text in sorted(set(re.findall(r'found logic loop.*(?:\n    .*){0,4}', log))): bad.append('LOOP ' + ' '.join(text.split()))
bad += ['allowance not needed: %s %s %s' % x for x in sorted(set(allow) - used)]
# one line for each CODE FILE NAME, with its count and its first text
heads = collections.OrderedDict()
for b in bad: heads.setdefault(b.split(': ')[0], []).append(b)
bad = ['%s%s' % (v[0], ' (%d times)' % len(v) if len(v) > 1 else '') for v in heads.values()]
for b in bad if '--list' in sys.argv else [b[:260] for b in bad[:40]]: print('FAIL ' + b)
print('%s coco3_lint_check: %d findings, %d allowances used' % ('FAIL' if bad else 'ok  ', len(bad), len(used)))
sys.exit(1 if bad else 0)
