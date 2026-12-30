#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""de25/rtl/T80_a5.vhd and T80pa_a5.vhd are rtl/t80's files (of BASE) as Quartus Prime Pro takes them: "u : entity work.X" for "u : work.X"
(Error 13780), and in T80.vhd one mask of 4 bits written with 9 (Error 13825), which keeps the low three bits.
usage: snk_t80_copy.py [--write|--control] [--ref BASE]   no argument: the copies are the ones this script makes"""
import re
import subprocess
import sys

BASE = sys.argv[sys.argv.index('--ref') + 1] if '--ref' in sys.argv else 'master'
fail = 0
for name, uses in (('T80', 3), ('T80pa', 1)):
    src = subprocess.run(['git', 'show', f'{BASE}:rtl/t80/{name}.vhd'], capture_output=True, check=True).stdout.decode('latin-1')
    new, n = re.subn(r'(?m)^(\s*\w+\s*:\s*)work\.', r'\1entity work.', src)
    assert n == uses, f'{name}: {n} direct instances, not {uses}'
    if name == 'T80':
        old = 'ioq := (ioq and x"7") xor (\'0\'&BusA);'
        assert new.count(old) == 1, 'the mask was not found once'
        new = new.replace(old, 'ioq := (ioq and "000000111") xor (\'0\'&BusA);')
    nl = '\r\n' if '\r\n' in src else '\n'
    new = f'-- DE25-Nano copy of rtl/t80/{name}.vhd, made by tb/de25/snk_t80_copy.py: do not edit.' + nl + new
    path = f'de25/rtl/{name}_a5.vhd'
    if '--write' in sys.argv:
        open(path, 'wb').write(new.encode('latin-1'))
        print('wrote ' + path)
        continue
    have = open(path, 'rb').read().decode('latin-1')
    if '--control' in sys.argv:
        have = have.replace('entity work.', 'work.', 1)
        fail |= have == new
    else:
        fail |= have != new
if '--write' not in sys.argv:
    if fail:
        sys.exit('FAILED: snk_t80_copy')
    print('ok   control: a hand edit is found' if '--control' in sys.argv else 'PASSED: snk_t80_copy, 2 files')
