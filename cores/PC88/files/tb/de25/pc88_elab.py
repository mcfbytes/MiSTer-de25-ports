#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Judges the logs of tb/de25/pc88_elab.sh: verilator's, slang's and yosys's, against tb/de25/pc88_elab.allow.
# usage: pc88_elab.py DIRECTORY   A line of the allow file: file|tag|text in the message|reason; one that nothing matches fails.
import re, sys
O = sys.argv[1]
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PROCASSWIRE', 'PINMISSING', 'PINCONNECTEMPTY',
       'SELRANGE', 'WIDTHTRUNC', 'CASEINCOMPLETE', 'CASEOVERLAP', 'MODDUP', 'REDEFMACRO', 'USEBEFOREDECL', 'ASCRANGE', 'WIDTHXZEXPAND'}
allow = [l.rstrip('\n').split('|') + [0] for l in open('tb/de25/pc88_elab.allow') if l.strip() and not l.startswith('#')]
fails, passed = [], 0
def judge(f, tag, text, where=''):
    global passed
    for a in allow:
        if a[0] == f and a[1] == tag and re.search('.*'.join(map(re.escape, a[2].split('*'))), text):
            a[-1] += 1; passed += 1; return
    fails.append('%s %s%s: %s' % (tag, f, where, text[:200]))
def name(f): return re.sub(r'^%s/fault/' % re.escape(O), '', f)
def core(f): return f.startswith(('rtl/', 'de25/rtl/')) and f != 'de25/rtl/ram_a5.sv' or f == 'PC8801SR.sv'     # ram_a5 is the framework's
text = '\n'.join(re.sub(r'//.*', '', open(f, errors='replace').read()) for f in open(O + '/pc88_elab.f').read().split('\n') if f and f[0] != '-')
def is_output(pin):     # no listed module has an input of that name (verilator does not print the port of an empty `.pin()`)
    dirs = {m.group(1) for m in re.finditer(r'\b(input|output|inout)\b[^;()]*?\b%s\b' % re.escape(pin), re.sub(r'\b(?=(?:input|output|inout)\b)', ';', text))}
    return dirs == {'output'}

lines = open(O + '/pc88_elab.log', errors='replace').read().splitlines()
n = 0
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    n += 1
    kind, tag, f, ln, text_ = m.groups(); f = name(f or '-')
    if kind == 'Error' and 'Exiting due to' in text_: continue
    if tag in ('PINMISSING', 'PINCONNECTEMPTY'):
        # the port's own line follows: an open output harms nothing, an input with a default has its value
        port = next((re.sub(r'^\s*\d+ \|', '', x) for x in lines[i + 1:i + 9] if re.match(r'\s*\d+ \|\s*[(,]?\s*(input|output|inout)\b', x)), '')
        if re.match(r'\s*[(,]?\s*output', port) or '=' in port: continue
        if tag == 'PINCONNECTEMPTY' and is_output(re.search(r"'(\w+)'", text_).group(1)): continue
    if tag == 'WIDTHTRUNC' and text_.startswith('Logical operator '): continue      # a vector tested against 0
    # a net narrower than the output that drives it is a WIDTHEXPAND to verilator
    if tag == 'WIDTHEXPAND' and 'Output port connection' in text_: tag = 'WIDTHTRUNC'
    if kind == 'Error' or tag == 'IMPLICIT' or (core(f) and tag in BAD): judge(f, tag or 'Error', text_, ':' + ln if ln else '')
if n < 100: fails.append('verilator said %d things: was the design read?' % n)

sl = open(O + '/slang.log', errors='replace').read()
if not re.search(r'^Build (succeeded|failed)', sl, re.M): fails.append('slang did not run: ' + sl[-200:])
for m in re.finditer(r'^(\S+?):(\d+): ERROR: (.*)', sl, re.M): judge(name(m.group(1)), 'slang', m.group(3), ':' + m.group(2))

ys = open(O + '/yosys.log', errors='replace').read()
if not re.search(r'^Found and reported \d+ problems', ys, re.M): fails.append('yosys did not reach its check: ' + ys[-400:])
for l in ys.splitlines():
    if re.search(r'ERROR: |conflicting drivers|conflicting with a constant|used but has no driver|logic loop', l): judge('emu', 'yosys', l)
for f in fails[:200]: print('FAIL ' + f)
if len(fails) > 200: print('FAIL and %d more' % (len(fails) - 200))
if len(sys.argv) < 3:
    for a in allow:
        if not a[-1]: fails.append(''); print('FAIL stale entry in pc88_elab.allow: ' + '|'.join(a[:3]))
print('%s: pc88_elab, %d allowed, %d failures' % ('FAILED' if fails else 'PASSED', passed, len(fails)))
sys.exit(1 if fails else 0)
