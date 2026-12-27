#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""de25/rtl/*_a5.vhd are upstream's files with every "pragma translate_off" region left out, and nothing else.

Line numbers stay upstream's: the opening marker becomes a note and the rest of a region empty lines.
usage: tb/de25/ql_vhdl_same.py [--write]   (--write makes the copies; without it they are compared)
After the AdventureVision port's script; whether Quartus Prime Pro honours the marker is not confirmed.
"""
import os, re, sys
T48 = 'rtl/T48/'
FILES = [T48 + n for n in ('opc_table', 'alu', 'clock_ctrl', 'cond_branch', 'decoder', 'dmem_ctrl')]
NOTE = '-- DE25: upstream\'s simulation-only text left out here (tb/de25/ql_vhdl_same.py)'
# text that could stop a tool which reads the regions; no listed file may still have it
RISKY = re.compile(r'tb_pack|\bnow\b|assert\s+false', re.I)

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))


def regions(name):
    """(text without the regions, text of the regions, number of regions)"""
    out, cut, on, n = [], [], False, 0
    for i, l in enumerate(open(name, encoding='latin-1', newline='').read().split('\n'), 1):
        m = re.match(r'(\s*)--\s*pragma\s+translate_(on|off)\s*$', l)
        if m and (m[2] == 'off') == on or m is None and re.search(r'translate_o(n|ff)', l):
            sys.exit('ql_vhdl_same: %s:%d: a marker this script does not read' % (name, i))
        if m and m[2] == 'off':
            on, n = True, n + 1
            out.append(m[1] + NOTE)
        elif m:
            on = False
            out.append('')
        elif on:
            cut.append(l)
            out.append('')
        else:
            out.append(l)
    if on:
        sys.exit('ql_vhdl_same: %s: a region without its end' % name)
    return '\n'.join(out), '\n'.join(re.sub(r'--.*', '', l) for l in cut), n


def copy(name):
    return 'de25/rtl/' + os.path.basename(name)[:-4] + '_a5.vhd'


bad = total = 0
FILES = [f + '.vhd' for f in FILES]
listed = [os.path.normpath('de25/' + m) for m in
          re.findall(r'^set_global_assignment -name VHDL_FILE \[file join \S+ (\S+) \]', open('de25/files_de25.qip').read(), re.M)]
base = [T48 + m for m in re.findall(r'^set_global_assignment -name VHDL_FILE \[file join \S+ (\S+) \]', open(T48 + 'T8049.qip').read(), re.M)]
for f in FILES:
    text, _, n = regions(f)
    total += n
    if '--write' in sys.argv[1:]:
        open(copy(f), 'w', encoding='latin-1', newline='').write(text)
    elif not os.path.exists(copy(f)) or open(copy(f), encoding='latin-1', newline='').read() != text:
        bad += 1
        print('FAIL %s is not %s without its regions' % (copy(f), f))
if sorted(listed) != sorted([copy(f) if f in FILES else f for f in base] + ['de25/rtl/rom_t49_a5.vhd']) or len(base) != 28:
    bad += 1
    print('FAIL de25/files_de25.qip: not T8049.qip\'s VHDL files, with the copies in place, and rom_t49_a5.vhd')
for f in listed:
    if not f.startswith('de25/') and RISKY.search(regions(f)[1]):
        bad += 1
        print('FAIL %s: a region that could stop the build is still in the project' % f)
print('%s: ql_vhdl_same, %d copies, %d regions, %d VHDL files listed, %d failures' %
      ('FAILED' if bad else 'PASSED', len(FILES), total, len(listed), bad))
sys.exit(1 if bad else 0)
