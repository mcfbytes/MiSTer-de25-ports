#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files that Quartus Prime Pro refuses, as edits: each de25/rtl/*_a5.vhd here must
# be its original with exactly the replacements below (de25/NOTES.md, "VHDL"). VHDL has no preprocessor to use here.
# usage: tb/de25/c64_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
EDITS = {
 ('rtl/cpu_6510.vhd', 'cpu_6510_a5.vhd'): [(1, 'cpu: work.T65', 'cpu: entity work.T65')],
 # these name only the 0/1 choices of a case over std_logic: CASES below
 ('rtl/fpga64_rgbcolor.vhd', 'fpga64_rgbcolor_a5.vhd'): [
  # a value before the case: with `others => null` alone GHDL makes a latch
  (1, '\tbegin\n\t\tcase palette is\n', '\tbegin\n\t\tr <= X"00"; g <= X"00"; b <= X"00";\n\t\tcase palette is\n')],
 # a formal associated in slices with expressions: whole signals in their place; the TOD divider's numbers halved, so that
 # no bit of its sum is constant (Warning 16788)
 ('rtl/fpga64_sid_iec.vhd', 'fpga64_sid_iec_a5.vhd'): [
  (1, 'signal sid_sel_r    : std_logic;\n',
      'signal sid_sel_r    : std_logic;\nsignal sid_ext_l    : std_logic_vector(17 downto 0);\nsignal sid_ext_r    : std_logic_vector(17 downto 0);\n'),
  (1, 'sid : sid_top\n', "sid_ext_l <= (17 => sid_ver(0) and sid_digifix, others => '0');\n"
                         "sid_ext_r <= (17 => sid_ver(1) and sid_digifix, others => '0');\n\nsid : sid_top\n"),
  (1, "\text_in_l(17) => sid_ver(0) and sid_digifix,\n\text_in_l(16 downto 0) => (others => '0'),\n", '\text_in_l => sid_ext_l,\n'),
  (1, "\text_in_r(17) => sid_ver(1) and sid_digifix,\n\text_in_r(16 downto 0) => (others => '0'),\n", '\text_in_r => sid_ext_r,\n'),
  (1, 'sum := sum + 120;', 'sum := sum + 60;'), (1, 'sum := sum + 100;', 'sum := sum + 50;'),
  (2, '32727266', '16363633'), (2, '31527954', '15763977')],
}
# how many case statements get an `others` arm
CASES = {'fpga64_rgbcolor_a5.vhd': 9, 'fpga64_sid_iec_a5.vhd': 1}
def others(text):
    """add `when others => null;` to each case statement without one; gives the text and how many"""
    out, stack, n = [], [], 0
    for line in text.split('\n'):
        c = line.split('--')[0].lower()
        if re.match(r'\s*end\s+case\b', c):
            if not stack.pop():
                out.append(line[:len(line) - len(line.lstrip())] + 'when others => null;'); n += 1
        elif re.match(r'\s*case\b', c):
            stack.append(False)
        elif stack and re.search(r'\bwhen\s+others\b', c):
            stack[-1] = True
        out.append(line)
    assert not stack
    return '\n'.join(out), n
bad = 0
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for n, a, b in edits:
        if t.count(a) != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, t.count(a), a, n)); bad = 1
        t = t.replace(a, b)
    if dst in CASES:
        t, n = others(t)
        if n != CASES[dst]:
            print('FAIL %s: %d case statements without others, wanted %d' % (src, n, CASES[dst])); bad = 1
    t = ''.join(c if ord(c) < 128 else '?' for c in t)
    t = '-- %s for the DE25-Nano: tb/de25/c64_vhdl.py holds the edits and checks this copy\n' % src + t
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv:
        open(p, 'w', newline='').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok
# no case statement in the VHDL files the project uses as they are may lack an `others` arm
for l in open('de25/files_de25.qip'):
    m = re.search(r'VHDL_FILE.*qip_path\) \.\./(\S+)', l)
    if m and others(open(m.group(1), encoding='latin-1').read())[1]:
        print('FAIL %s: a case statement without others' % m.group(1)); bad = 1
print('FAILED: c64_vhdl' if bad else 'PASSED: c64_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
