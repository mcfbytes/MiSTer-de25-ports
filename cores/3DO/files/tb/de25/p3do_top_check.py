#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges one log of tb/de25/p3do_top.sh.  usage: p3do_top_check.py verilator|slang|yosys LOG
What may pass is in p3do_top.allow, one file and one name a line; a line that nothing matches is a failure too."""
import re
import sys

BAD = ('IMPLICIT', 'IMPLICITSTATIC', 'MULTIDRIVEN', 'UNDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP',
       'LATCH', 'SELRANGE', 'CASEOVERLAP', 'PINMISSING', 'WIDTHTRUNC', 'WIDTHEXPAND')
# Not judged: CASEINCOMPLETE (a value held on purpose; where it would make a latch, LATCH says so), CASEX and COMBDLY (the
# same hardware as casez and =), UNOPTFLAT (a loop between whole vectors; yosys looks bit by bit)
ANYWHERE = ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'BLKANDNBLK', 'MODDUP')   # the framework's files too
CORE = re.compile(r'(3DO\.sv|rtl/|de25/rtl/)')

mode, log = sys.argv[1], open(sys.argv[2], errors='replace').read()
lines = log.splitlines()
allow = {}
for l in open('tb/de25/p3do_top.allow'):
    if l.strip() and not l.startswith('#'):
        f, tag, name, why = l.rstrip('\n').split('|')
        if (tag == mode) if tag in ('slang', 'yosys') else (mode == 'verilator'):
            allow[f, tag, name] = 0
bad = []


def judge(f, tag, name, text):
    if (f, tag, name) in allow:
        allow[f, tag, name] += 1
    else:
        bad.append('%s: %s' % (tag, text))


def output_pin(i):       # the message goes on with the port's own line; an open output harms nothing
    for l in lines[i + 1:i + 9]:
        if l[:1] == '%':
            break
        if re.match(r'\s*\d+ \|\s*output\b', l):
            return True
    return False


if mode == 'verilator':
    seen, cond, wider = 0, 0, 0
    for i, l in enumerate(lines):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:([^\s:]+):(\d+):\d+: )?(.*)', l)
        if not m:
            continue
        seen += 1
        kind, tag, f, ln, text = m.groups()
        f = f or ''
        if kind == 'Error':
            bad.append(l)
            continue
        if tag not in BAD or not (CORE.match(f) or tag in ANYWHERE):
            continue
        if tag == 'PINMISSING' and output_pin(i):
            continue
        # !vector and vector ? a : b test the whole vector against 0: nothing is cut
        if tag == 'WIDTHTRUNC' and text.startswith('Logical operator '):
            cond += 1
            continue
        # IEEE 1800 extends a narrow operand; a net NARROWER than the output that drives it is a cut, under this name too
        if tag == 'WIDTHEXPAND' and text.startswith('Operator '):
            wider += 1
            continue
        n = re.search(r"port connection '(\w+)'|'([^']+)'", text)
        judge(f, tag, (n.group(1) or n.group(2)) if n else '', '%s:%s: %s' % (f, ln, text))
    if not seen:
        bad.append('no message at all: was the design read?')
    print('verilator: %d messages; in the core %d vectors tested as conditions and %d operands extended, both harmless' % (seen, cond, wider))
elif mode == 'slang':
    if not re.search(r'^Build (succeeded|failed)', log, re.M):
        bad.append('slang did not run: ' + log[-200:])
    for l in lines:
        m = re.match(r"(?:([^\s:]+):\S* )?(?:ERROR|.*\berror): (.*)", l)
        if m and not m.group(2).startswith('Design elaboration failed'):
            n = re.search(r"'(\w+)' used before its declaration", m.group(2))
            judge(m.group(1) or '', 'slang', n.group(1) if n else '', l)
else:
    if not re.search(r'^Found and reported \d+ problems', log, re.M):
        bad.append('yosys did not reach its check: ' + log[-300:])
    flat = next((i for i, l in enumerate(lines) if 'Executing FLATTEN' in l), len(lines))
    if not any(re.match(r'Found and reported', l) for l in lines[flat:]):
        bad.append('yosys did not check the flat netlist')
    for i, l in enumerate(lines):
        if 'logic loop' in l:              # a latch without an enable is one too; its cells and wires follow
            at = re.findall(r'^ +(?:wire|cell) .*?source: (\S+)', '\n'.join(lines[i + 1:i + 40]), re.M)
            judge('', 'yosys', '', 'loop through ' + (at[0] if at else '?'))
        elif 'Latch inferred' in l or 'ERROR: ' in l or 'conflicting drivers' in l or ('has no driver' in l and i < flat):
            # in the flat netlist an open input has no driver: PINMISSING has judged those
            m = re.search(r'conflicting drivers for (\w+)\S*\.\\(\w+)', l) or re.search(r'Wire (\w+)\S*\.\\(\w+)', l)
            judge(m.group(1) if m else '', 'yosys', m.group(2) if m else '', l)
bad += ['stale line in p3do_top.allow: ' + '|'.join(a) for a in allow if not allow[a]]
for b in bad[:60]:
    print('FAIL %s %s' % (mode, b[:260]))
print('%s %s: %d findings, %d allowed' % ('FAIL' if bad else 'ok  ', mode, len(bad), sum(allow.values())))
sys.exit(1 if bad else 0)
