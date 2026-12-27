# SPDX-License-Identifier: GPL-3.0-or-later
# Judges the logs of tb/de25/ws_top.sh: every finding must be absent or named in tb/de25/ws_top.allow (KIND FILE NAME),
# and every line there must still be needed. usage: ws_top.py OUT
import os, re, sys
O = sys.argv[1]
allow, used, bad = {}, set(), []
for l in open('tb/de25/ws_top.allow'):
    l = l.split('#')[0].split()
    if l: allow[tuple(l)] = 1
def find(kind, f, name, text):
    k = (kind, f, name)
    if k in allow: used.add(k)
    else: bad.append('%s %s %s: %s' % (kind, f, name, text.strip()[:220]))
def core(f): return f == 'WonderSwan.sv' or f.startswith(('rtl/', 'de25/rtl/'))
FATAL = ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'BLKANDNBLK', 'MODDUP')   # in any file
CORE = ('UNDRIVEN', 'WIDTHTRUNC', 'SELRANGE', 'LATCH', 'COMBDLY', 'CASEINCOMPLETE', 'CASEOVERLAP', 'SYNCASYNCNET', 'WIDTHCONCAT')
n = 0
for l in open(O + '/lint.log'):
    if l.startswith('%Error'): bad.append(l.strip()[:250]); continue
    m = re.match(r'%Warning-(\w+): ([^:]+):\d+:\d+: (.*)', l)
    if not m: continue
    n += 1
    k, f, t = m.groups()
    q = re.findall(r"'([^']*)'", t)
    name = q[-1].split('.')[-1] if q else '-'
    if k in FATAL: find(k, f, name, t)
    elif k == 'UNUSEDSIGNAL':
        if 'not driven' in t and core(f): find('UNDRIVEN', f, name, t)
    elif k in CORE and core(f):
        # "expects 1 bit": a bus used as a truth value (!div, a && bus), which loses nothing
        if k == 'WIDTHTRUNC' and re.match(r'Logical operator \w+ expects 1 bit ', t): continue
        find(k, f, name, t)
    elif k == 'WIDTHEXPAND' and core(f) and t.startswith('Output port'):   # a net narrower than the output that drives it
        find('NARROW', f, q[0], t)
if not n: bad.append('verilator said nothing')
for log, strict in (('slang.log', 1), ('slang2.log', 0)):
    s = open(O + '/' + log).read()
    if 'Top level design units:' not in s: bad.append(log + ': slang did not elaborate')
    for f, t in re.findall(r'^([^\s:]+):\d+: (?:ERROR|error): (.*)', s, re.M):
        m = re.match(r"identifier '(\w+)' used before its declaration", t)
        if m and strict: find('BEFORE', f, m.group(1), t)
        else: bad.append('%s %s: %s' % (log, f, t))
    if strict: continue
    if not re.search(r'Yosys 0\.\d+.*\nTime spent', s): bad.append(log + ': did not end cleanly')
    for f, t in re.findall(r'^([^\s:]+):\d+: Warning: (.*)', s, re.M):
        m = re.match(r"input port '(\w+)' has no connection", t)
        if m and core(f): find('OPENINPUT', f, m.group(1), t)
for log in ('check.log', 'check_vhdl.log'):
    s = open(O + '/' + log).read()
    if not re.search(r'Found and reported \d+ problems', s): bad.append(log + ': yosys check did not run')
    for t in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', s, re.M):
        m = re.match(r'(?:multiple conflicting drivers for|Wire) (?:\$paramod\S*\\)?(\w+)\S*\.\\(\S+)', t)
        find('NET', m.group(1) if m else log, m.group(2) if m else '-', t)
for k in sorted(set(allow) - used): bad.append('ws_top.allow: no longer needed: ' + ' '.join(k))
print('ws_top: %d verilator warnings read; %d findings allowed by name, %d not' % (n, len(used), len(bad)))
for b in sorted(set(bad)): print('  ' + b)
sys.exit(1 if bad else 0)
