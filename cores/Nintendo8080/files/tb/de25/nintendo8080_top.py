#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges nintendo8080_top.sh's three logs in OUTDIR against tb/de25/nintendo8080_top.allow (file|tag|text of the message|reason; an entry that
matches nothing is a failure too).  usage: nintendo8080_top.py OUTDIR [--list]"""
import re
import sys

O = sys.argv[1]
SHOW = '--list' in sys.argv
CORE = re.compile(r'(Nintendo8080\.sv|rtl/|de25/rtl/)')
OURS = re.compile(r'(Nintendo8080\.sv|de25/rtl/)')      # the widths of upstream's own files are upstream's


def ports(kind):        # the names of the ports of that direction in the core's modules and hps_io
    names = set()
    for f in ['sys/hps_io.sv'] + [x for x in open(O + '/files').read().split() if CORE.match(re.sub(r'^.*/plant/', '', x))]:
        s = re.sub(r'//[^\n]*|/\*.*?\*/|\(\*[^)]*\*\)|`[^\n]*|\[[^]]*\]', ' ', open(f, encoding='latin-1').read(), flags=re.S | re.M)
        for k, body in re.findall(r'\b(input|output|inout)\b([^;()]*?)(?=\b(?:input|output|inout)\b|;|\))', s):
            if k == kind:
                names |= {m.group(1) for m in (re.search(r'(\w+)\s*(?:=.*)?$', x.strip()) for x in body.split(',')) if m}
    return names


OUTS = ports('output') - ports('input')

allow = {}
for l in open('tb/de25/nintendo8080_top.allow'):
    if l.strip() and l[0] != '#':
        f, tag, text, why = l.rstrip('\n').split('|')
        allow[(f, tag, text)] = 0
bad = []


def judge(f, tag, text):
    for k in allow:
        if (k[0] == f or k[0][-1] == '/' and f.startswith(k[0])) and k[1] == tag and k[2] in text:
            allow[k] += 1
            return
    bad.append('%s %s: %s' % (tag, f, text))


def log(n):
    t = open('%s/%s' % (O, n), encoding='utf-8', errors='replace').read()
    return re.sub(r'[^\s:]*/plant/', '', t)


t = log('lint.log')
if '%Warning' not in t:
    bad.append('verilator said nothing')
n = 0
for kind, tag, f, text in re.findall(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):\d+:\d+: )?(.*)$', t, re.M):
    n += 1
    if kind == 'Error' or tag in ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP'):
        judge(f, tag or 'ERROR', text)
    elif CORE.match(f) and tag in ('UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'PINMISSING', 'PINCONNECTEMPTY') or (tag.startswith('WIDTH') and OURS.match(f)):
        m = re.search(r"(?:missing pin|empty reference): '(\w+)'", text)
        if not (m and m.group(1) in OUTS):      # an output nobody reads
            judge(f, tag, text)
print('verilator: %d messages' % n)
t = log('slang.log')
if not re.search(r'^(Build|Top level design)', t, re.M):
    bad.append('slang did not run: ' + t[-200:])
for f, text in re.findall(r'^(?:([^\s:]+):\d+: )?ERROR: (.*)$', t, re.M):
    if 'elaboration failed' not in text and 'Compilation failed' not in text:
        judge(f, 'SLANG', text)
t = log('check.log')
m = re.search(r'Found and reported \d+ problems', t)
if not m:
    bad.append('yosys check did not run: ' + t[-300:])
else:
    print('yosys: ' + m.group(0))
for text in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', t, re.M):
    judge('emu', 'CHECK', text)
for text in re.findall(r'connect \\Q (.*)', log('latch.log')):
    judge('emu', 'LATCH', text)
bad += ['nintendo8080_top.allow, nothing matches: %s|%s|%s' % k for k, c in allow.items() if not c]
for b in bad if SHOW else bad[:60]:
    print('FAIL ' + b[:260])
print('%s: nintendo8080_top, %d findings, %d allowed' % ('FAILED' if bad else 'PASSED', len(bad), sum(allow.values())))
sys.exit(1 if bad else 0)
