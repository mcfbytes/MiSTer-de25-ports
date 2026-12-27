#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Judges the logs of tb/de25/aquarius_top.sh. Each finding is a FAIL line; tb/de25/aquarius_top.allow has the exceptions, one
# per line: file|tag|a regular expression for the message|reason. An exception that fits nothing fails too.
import re, sys
O = sys.argv[1]
read = lambda n: open(O + '/' + n, errors='replace').read()
short = lambda s: re.sub(r'[^\s:\'"]*/aquarius_top/planted/', '', s)
allow = []
for l in open('tb/de25/aquarius_top.allow'):
    if l.strip() and l[0] != '#':
        x = l.rstrip('\n').split('|')   # the expression may hold a | too
        allow.append([x[0], x[1], '|'.join(x[2:-1]), x[-1], 0])
found = []
def judge(f, ln, tag, text):
    for a in allow:
        if a[0] == f and a[1] == tag and re.search(a[2], text): a[-1] += 1; return
    found.append('%s %s:%s: %s' % (tag, f, ln, text))
always = ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP')
core = lambda f: f == 'Aquarius.sv' or f.startswith(('rtl/', 'de25/rtl/'))
lint = short(read('lint.log')); n = 0
# a message, then its indented lines: "Location of port declaration" shows the port's direction
for m in re.finditer(r'^%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)\n((?:[ .].*\n)*)', lint, re.M):
    kind, tag, f, ln, text, more = m.groups(); f = f or ''; n += 1
    if kind == 'Error': judge(f, ln, tag or 'Error', text) if 'Exiting due to' not in text else None
    elif tag in always: judge(f, ln, tag, text)
    elif core(f):
        # style, or a power-up value; a `case` that needs a latch says LATCH too. And zeros added on the left, unless a net
        # is narrower than the output that drives it
        if tag in ('EOFNEWLINE', 'SIMILARNAME', 'CASEX', 'CASEINCOMPLETE', 'PROCASSINIT') or tag == 'WIDTHEXPAND' and not text.startswith('Output port connection'): continue
        if tag == 'WIDTHTRUNC' and text.startswith('Logical operator'): continue   # a vector as a condition is a test for zero: no bit is cut
        if tag in ('PINMISSING', 'PINCONNECTEMPTY'):
            d = re.search(r'\|\s*(input|output|inout)\b', more)
            if tag == 'PINMISSING' and d and d.group(1) == 'output': continue
            text += ' (%s)' % (d.group(1) if d else 'direction not shown')
        judge(f, ln, tag, text)
if n < 10: found.append('verilator said nothing')
s = short(read('slang.log'))
if not re.search(r'^Build (succeeded|failed)', s, re.M): found.append('slang did not end: ' + s[-300:])
for m in re.finditer(r'^(\S+?):(\d+):(?:\d+:)? ERROR: (.*)', s, re.M): judge(m.group(1), m.group(2), 'slang', m.group(3))
y = short(read('yosys.log'))
if not re.search(r'^Found and reported \d+ problems', y, re.M): found.append('yosys did not reach its end: ' + ' '.join(re.findall(r'.*ERROR.*', y)[:4]) + y[-200:])
y = y[y.rfind('Executing CHECK pass'):]
for m in re.finditer(r'^Warning: (.*)', y, re.M):
    if re.match(r'multiple conflicting drivers for a5_tdp\$\S*\.\\i \[\d+\]:$', m.group(1)): continue   # a loop variable of two always blocks, no hardware
    judge('emu', 0, 'yosys', m.group(1))
for e in ('T80s', 'main_rom', 'char_rom', 'Pla1', 'PS2_to_matrix'):   # aquarius_vhdl.sh's log of each netlist: a latch or an undriven net shows here
    for l in read(e + '.err').splitlines():
        m = re.search(r'([\w.]+\.vhd):(\d+):\d+:(warning.*)', l)
        if m: judge(m.group(1), m.group(2), 'ghdl', m.group(3))
for a in allow:
    if not a[-1]: found.append('stale entry in aquarius_top.allow: ' + '|'.join(a[:3]))
for l in sorted(set(found)): print('FAIL ' + l[:230])
print('%s: aquarius_top, %d messages read, %d allowed, %d failures' % ('FAIL' if found else 'PASS', n, sum(a[-1] for a in allow), len(set(found))))
sys.exit(bool(found))
