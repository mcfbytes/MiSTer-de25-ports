#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/opl3prg_lo.mem and opl3prg_hi.mem: the two byte lanes of upstream's rtl/opl3/opl3prg.mem (16-bit words), for
# de25/rtl/c64_opl_a5.sv. usage: tb/de25/c64_opl_mem.py [--write]   (check, or write them again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
words = open('rtl/opl3/opl3prg.mem').read().split()
bad = len(words) != 4096 or any(not re.fullmatch('[0-9A-Fa-f]{4}', w) for w in words)
if bad: print('FAIL rtl/opl3/opl3prg.mem is not 4096 words of 4 hex digits')
for name, cut in (('lo', slice(2, 4)), ('hi', slice(0, 2))):
    p, t = 'de25/rtl/opl3prg_%s.mem' % name, '\n'.join(w[cut] for w in words) + '\n'
    if '--write' in sys.argv: open(p, 'w').write(t)
    ok = os.path.exists(p) and open(p).read() == t
    print('%s %s' % ('ok  ' if ok else 'FAIL', p)); bad |= not ok
print('FAILED: c64_opl_mem' if bad else 'PASSED: c64_opl_mem, 4096 words')
sys.exit(bad)
