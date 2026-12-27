#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Reads the logs of tb/de25/fm7_lint.sh and prints what tb/de25/fm7_lint.allow does not name. An entry is FILE|TAG|TEXT|REASON;
# one that nothing uses is "stale" and fails too. usage: fm7_lint_check.py LOGDIR OUT [FILE COPY]
import os
import re
import sys

d, out, orig, copy = (sys.argv[1:] + ['', ''])[:4]
BAD = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PROCASSWIRE', 'USEBEFOREDECL',
       'PINMISSING', 'SELRANGE', 'WIDTHTRUNC', 'WIDTHEXPAND', 'CASEINCOMPLETE', 'CASEOVERLAP', 'IMPLICITSTATIC', 'ASCRANGE')
allow = [l.rstrip('\n').split('|') + [0] for l in open('tb/de25/fm7_lint.allow') if l.strip() and l[0] != '#']
bad = []


def name(f):
    return orig if copy and f.endswith(copy) else f.replace(os.getcwd() + '/', '')


def core(f):
    return f.startswith(('rtl/', 'de25/rtl')) or f == 'FM-7_MiSTer.sv'


def report(f, tag, text, line):
    for a in allow:
        if a[0] == f and a[1] == tag and re.search(a[2], text):
            a[-1] += 1
            return
    bad.append('%s %s:%s: %s' % (tag, f, line, text))


log = open(d + '/verilator.log', errors='replace').read().splitlines()
for i, l in enumerate(log):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m or 'Exiting due to' in l:
        continue
    kind, tag, f, line, text = m.groups()
    f = name(f or '')
    if tag == 'PINMISSING':
        port = next((x for x in log[i + 1:i + 9] if x[:1] == '%' or re.match(r'\s*\d+ \|\s*(output|input|inout)\b', x)), '')
        if re.match(r'\s*\d+ \|\s*output\b', port):
            continue                    # an output left open harms nothing
    # an operand tested as a whole is not cut
    if tag == 'WIDTHTRUNC' and text.startswith('Logical operator '):
        continue
    # an operand Verilator widens keeps its value; only a port that is wider than its net is another matter
    if tag == 'WIDTHEXPAND' and 'port connection' not in text:
        continue
    if kind == 'Error' or tag == 'IMPLICIT' or (core(f) and tag in BAD):
        report(f, tag or kind, text, line)
if not any(l.startswith('%Warning') for l in log):
    bad.append('verilator wrote no warning at all: was the design read?')

sl = open(d + '/slang.log', errors='replace').read()
if not re.search(r'^Build (succeeded|failed)', sl, re.M):
    bad.append('slang did not run: ' + sl[-300:])
if 'Design elaboration failed' in sl and not re.search(r'^\S+?:\d+:(?:\d+:)? ERROR: ', sl, re.M):
    bad.append('slang failed without naming a line')
for l in sl.splitlines():
    m = re.match(r'(\S+?):(\d+):(?:\d+:)? ERROR: (.*)', l)
    if m:
        report(name(m.group(1)), 'slang', m.group(3), m.group(2))
    elif 'ERROR' in l and 'Design elaboration failed; see full log' not in l:     # that line only sums the others up
        bad.append('slang ' + l)

ys = open(d + '/yosys.log', errors='replace').read()
if not re.search(r'^Found and reported \d+ problems', ys, re.M):
    bad.append('yosys did not reach its check: ' + ys[-400:])
got = {}
for l in ys.splitlines():
    if ' ERROR: ' in l or re.search(r'onflicting |used but has no driver|logic loop', l):
        k = re.sub(r'\$\S+?(?=[. ]|$)', '', re.sub(r'\[\d+(:\d+)?\]', '', l))
        got[k] = got.get(k, 0) + 1
for k, n in got.items():
    report('yosys', 'check', '%s (%d)' % (k, n), 0)
if os.path.exists(d + '/loops.log'):
    lo = open(d + '/loops.log', errors='replace').read()
    if not re.search(r'^Found and reported \d+ problems', lo, re.M):
        bad.append('loops: yosys did not reach its check: ' + lo[-300:])
    bad += ['loops ' + l for l in lo.splitlines() if 'logic loop' in l]
bad += ['stale entry in fm7_lint.allow: ' + '|'.join(a[:3]) for a in allow if not a[-1]] if not copy else []
print('\n'.join('FAIL ' + b for b in bad) if bad else 'findings allowed by name: %d' % sum(a[-1] for a in allow))
sys.exit(1 if bad else 0)
