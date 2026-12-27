#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files that Quartus Prime Pro refuses, as edits: each de25/rtl/*_a5.vhd here must
# be its original with exactly the replacements below (de25/NOTES.md, "VHDL"). VHDL has no preprocessor to use here.
# usage: tb/de25/c128_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import hashlib, os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
EDITS = {
 ('rtl/cpu_z80.vhd', 'cpu_z80_a5.vhd'): [(1, 'cpu: work.T80pa', 'cpu: entity work.T80pa')],
 # these name only the 0/1 choices of a case over std_logic: CASES below
 # a value before the cases: with `others => null` alone GHDL makes a latch
 ('rtl/fpga64_rgbcolor.vhd', 'fpga64_rgbcolor_a5.vhd'): [
  (1, '\tbegin\n\t\tif invertV', '\tbegin\n\t\tr <= X"00"; g <= X"00"; b <= X"00";\n\t\tif invertV')],
 ('rtl/rgbicolor.vhd', 'rgbicolor_a5.vhd'): [
  (1, '\tbegin\n\t\tif palette(', '\tbegin\n\t\tr <= X"00"; g <= X"00"; b <= X"00";\n\t\tif palette(')],
 # four bits `and` two: numeric_std wants equal lengths. The bank is masked in its two bits, the upper two are 0
 ('rtl/mmu8722.vhd', 'mmu8722_a5.vhd'): [
  (1, 'crBank <= "00" & reg_cr(7 downto 6) and cpuMask;', 'crBank <= "00" & (reg_cr(7 downto 6) and cpuMask);'),
  # a value before the case, as for the colour tables
  (1, '\tvariable rBank: unsigned(1 downto 0);\n\tbegin\n', '\tvariable rBank: unsigned(1 downto 0);\n\tbegin\n\t\trBank := "11";\n')],
 ('rtl/fpga64_buslogic.vhd', 'fpga64_buslogic_a5.vhd'): [],
 # a formal associated in slices with expressions: whole signals in their place; the TOD divider's numbers halved, so that
 # no bit of its sum is constant (Warning 16788); the VDC's reset through two flops of its own clock
 ('rtl/fpga64_sid_iec.vhd', 'fpga64_sid_iec_a5.vhd'): [
  (1, 'signal sid_sel_r    : std_logic;\n',
      'signal sid_sel_r    : std_logic;\nsignal sid_ext_l    : std_logic_vector(17 downto 0);\nsignal sid_ext_r    : std_logic_vector(17 downto 0);\n'),
  (1, 'sid : sid_top\n', "sid_ext_l <= (17 => sid_ver(0) and sid_digifix, others => '0');\n"
                         "sid_ext_r <= (17 => sid_ver(1) and sid_digifix, others => '0');\n\nsid : sid_top\n"),
  (1, "   ext_in_l(17) => sid_ver(0) and sid_digifix,\n   ext_in_l(16 downto 0) => (others => '0'),\n", '   ext_in_l => sid_ext_l,\n'),
  (1, "   ext_in_r(17) => sid_ver(1) and sid_digifix,\n   ext_in_r(16 downto 0) => (others => '0'),\n", '   ext_in_r => sid_ext_r,\n'),
  (1, 'sum := sum + 120;', 'sum := sum + 60;'), (1, 'sum := sum + 100;', 'sum := sum + 50;'),
  (2, '32727266', '16363633'), (2, '31527954', '15763977'),
  (1, "signal reset_t80    : std_logic := '1';\n",
      "signal reset_t80    : std_logic := '1';\nsignal vdcReset_s   : std_logic_vector(1 downto 0) := \"11\";\n"
      "attribute altera_attribute : string;\n"
      'attribute altera_attribute of vdcReset_s : signal is "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS";\n'),
  (1, "      enableVdc_sl <= enableVdc_sl(0) & enableVdc;\n",
      "      enableVdc_sl <= enableVdc_sl(0) & enableVdc;\n      vdcReset_s <= vdcReset_s(0) & reset;\n"),
  (1, "   clk => clk_vdc,\n   reset => reset,\n", "   clk => clk_vdc,\n   reset => vdcReset_s(1),\n")],
}
# how many case statements get an `others` arm
CASES = {'fpga64_rgbcolor_a5.vhd': 18, 'rgbicolor_a5.vhd': 4, 'mmu8722_a5.vhd': 1, 'fpga64_buslogic_a5.vhd': 3, 'fpga64_sid_iec_a5.vhd': 1}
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
    t = '-- %s for the DE25-Nano: tb/de25/c128_vhdl.py holds the edits and checks this copy\n' % src + t
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv:
        open(p, 'w', newline='').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok
# the tape player: upstream's text up to the inside of its scfifo; the colour RAM: upstream's entity. What each replaces
# is pinned by its hash, so an upstream change to it is seen too
def sha(s):
    return hashlib.sha256(s.encode()).hexdigest()[:16]
def lf(p):
    return open(p, encoding='latin-1', newline='').read().replace('\r\n', '\n')
up, my, p = lf('rtl/c1530.vhd'), lf('de25/rtl/c1530_a5.vhd'), 'de25/rtl/c1530_a5.vhd'
a, b = up.index('ARCHITECTURE SYN OF tap_fifo IS'), my.index('ARCHITECTURE A5 OF tap_fifo IS')
lib = 'LIBRARY altera_mf;\nUSE altera_mf.all;\n\n'
e = my.index('END A5;') + len('END A5;')
top, ent = up[:a].replace(lib, '').split('LIBRARY ieee;\nUSE ieee.std_logic_1164.all;\n\nENTITY tap_fifo IS\n')
top, arch = top.rstrip('\n') + '\n', my[b:e]
# `entity work.tap_fifo` must be analysed before c1530 uses it: the FIFO stands first
ent = 'LIBRARY ieee;\nUSE ieee.std_logic_1164.all;\n\nENTITY tap_fifo IS\n' + ent
want = ('-- rtl/c1530.vhd for the DE25-Nano, its FIFO replaced: tb/de25/c128_vhdl.py checks this copy (de25/NOTES.md, "VHDL")\n'
        + ent + arch + '\n\n' + top)
if '--write' in sys.argv:
    open(p, 'w', encoding='latin-1', newline='').write(want); my = want
ok = my == want and up.count(lib) == 1 and sha(up[a:]) == '8b3e93698657284b'
print('%s %s = rtl/c1530.vhd but for its FIFO' % ('ok  ' if ok else 'FAIL', p)); bad |= not ok
def entity(t):
    return ' '.join(re.search(r'\nentity spram is.*?\nend spram;', t, re.S).group(0).split())
up = lf('rtl/spram.vhd')
ok = entity(up) == entity(lf('de25/rtl/spram_a5.vhd')) and sha(up) == 'e19d345b63060a83'
print('%s de25/rtl/spram_a5.vhd has the entity of rtl/spram.vhd' % ('ok  ' if ok else 'FAIL')); bad |= not ok
# no case statement in the VHDL files the project uses as they are may lack an `others` arm; T80_MCode.vhd's seven are
# over bit_vector and name every value
for l in open('de25/files_de25.qip'):
    m = re.search(r'VHDL_FILE.*qip_path\) \.\./(\S+)', l)
    if m and not m.group(1).endswith('T80_MCode.vhd') and others(open(m.group(1), encoding='latin-1').read())[1]:
        print('FAIL %s: a case statement without others' % m.group(1)); bad = 1
print('FAILED: c128_vhdl' if bad else 'PASSED: c128_vhdl, %d copies' % (len(EDITS) + 2))
sys.exit(bad)
