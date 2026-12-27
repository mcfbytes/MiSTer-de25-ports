# SPDX-License-Identifier: GPL-3.0-or-later
# Judges the logs of zx81_top.sh: Verilator's, slang's and yosys's. usage: python3 -I tb/de25/zx81_top.py OUT ARM [fault]
# zx81_top.allow has one finding a line: TOOL or TOOL@ARM ; regular expression (one file, one name) ; reason
import re
import sys

O, arm = sys.argv[1:3]
bad = []


def log(tool):
    s = open('%s/%s.%s.log' % (O, arm, tool), errors='replace').read()
    return re.sub(r'[^\s:]*/planted/', '', s)           # a planted ZX81.sv is judged as the file it stands for


# every Verilator message with its first indented lines, as one line; an open pin's direction is in the port line below it
msgs = re.split(r'(?m)^(?=%(?:Warning|Error))', log('lint'))[1:]
CORE = r'^%Warning-\w+: (?:[^: ]*/)?(ZX81\.sv|(?:de25/)?rtl/[^: ]*\.s?v|[^: ]*/ltc2308\.sv|[^: ]*/adc\.sv):'
ANY = r'^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP):'
OWN = r'^%Warning-(WIDTH\w*|UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING|PINCONNECTEMPTY|CASEINCOMPLETE|CASEOVERLAP|SELRANGE|COMBDLY|BLKSEQ|INITIALDLY|MULTITOP|ALWCOMBORDER):'
for m in msgs:
    head = m.split('\n')[0]
    if re.search(ANY, head):
        bad.append(('verilator', head))
    elif re.search(CORE, head) and re.search(OWN, head):
        if 'WIDTHEXPAND: sys/ltc2308.sv' in head:
            continue                                   # framework text, values widened with zeros: nothing of the core is cut
        if ': Logical operator ' in head:
            continue                                   # `!bus`, `if (bus)`, `bus && x`: every bit is tested, none is cut
        if head.startswith('%Warning-PIN') and re.search(r'\|\s*output\b', m):
            continue                                   # an output left open
        bad.append(('verilator', head))
s = log('slang')
if not re.search(r'(?m)^Build (succeeded|failed)', s):
    bad.append(('slang', 'did not run: ' + s[-300:].replace('\n', ' ')))
bad += [('slang', x) for x in s.split('\n') if ': ERROR: ' in x]
y = log('yosys')
if len(re.findall(r'(?m)^Found and reported \d+ problems', y)) != 2:
    bad.append(('yosys', 'did not reach its check: ' + y[-300:].replace('\n', ' ')))
yl = y.split('\n')
for i, x in enumerate(yl):
    if re.search(r'ERROR: |onflicting|has no driver|logic loop', x) and not x.startswith('Found and'):
        bad.append(('yosys', x))
allow = [[p.strip() for p in x.split(' ; ')] for x in open('tb/de25/zx81_top.allow') if x.strip() and x[0] != '#']
allow = [[t.split('@')[0], rx, why] for t, rx, why in allow if t.split('@')[1:] in ([], [arm])]    # TOOL@adc: that arm only
left, used = [], set()
for tool, text in bad:
    for i, (t, rx, why) in enumerate(allow):
        if t == tool and re.search(rx, text):
            used.add(i)
            break
    else:
        left.append('%s %s' % (tool, re.sub(r' \[\d+\]', ' [n]', text)[:300]))
for x in sorted(set(left)):
    print('FAIL ' + x)
idle = [] if len(sys.argv) > 3 and sys.argv[3] else [allow[i][1] for i in range(len(allow)) if i not in used]
for x in idle:
    print('FAIL zx81_top.allow: matches nothing: ' + x)
print('zx81_top %s: %d messages of verilator, %d findings allowed, %d not' % (arm, len(msgs), len(bad) - len(left), len(left)))
sys.exit(1 if left or idle else 0)
