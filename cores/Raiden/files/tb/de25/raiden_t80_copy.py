#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""de25/rtl/T80_a5.vhd is rtl/sound/t80/T80.vhd (of BASE) with one expression's two sides made the same length, which Quartus Prime Pro
asks for (Error 13825): `ioq and x"7"` (9 bits and 4) keeps the low three bits; tb/de25/raiden_t80.sh shows it.
usage: raiden_t80_copy.py [--write|--control] [--ref BASE]   no argument: the copy is the one this script makes"""
import subprocess
import sys

BASE = sys.argv[sys.argv.index('--ref') + 1] if '--ref' in sys.argv else 'master'
src = subprocess.run(['git', 'show', BASE + ':rtl/sound/t80/T80.vhd'], capture_output=True, check=True).stdout.decode('latin-1')
old = 'ioq := (ioq and x"7") xor (\'0\'&BusA);'
assert src.count(old) == 1, 'the expression was not found once'
nl = '\r\n' if '\r\n' in src else '\n'
new = ('-- DE25-Nano copy of rtl/sound/t80/T80.vhd, made by tb/de25/raiden_t80_copy.py: do not edit (de25/NOTES.md, "The Z80").' + nl
       + src.replace(old, 'ioq := (ioq and "000000111") xor (\'0\'&BusA);'))
path = 'de25/rtl/T80_a5.vhd'
if '--write' in sys.argv:
    open(path, 'wb').write(new.encode('latin-1'))
    print('wrote ' + path)
elif '--control' in sys.argv:
    have = open(path, 'rb').read().decode('latin-1')
    if have.replace('000000111', '000000011') == new:
        sys.exit('FAIL control: a hand edit is not found')
    print('ok   control: a hand edit is found')
else:
    if open(path, 'rb').read().decode('latin-1') != new:
        sys.exit('FAILED: raiden_t80_copy')
    print('PASSED: raiden_t80_copy, 1 file')
