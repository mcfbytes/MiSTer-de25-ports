#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of the two VHDL sound chips, as edits: each de25/rtl/*_a5.vhd must be its original with exactly the
# replacements below (de25/NOTES.md, "The sound chips"). VHDL has no preprocessor, so the DE10 build keeps the originals.
# usage: tb/de25/adam_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

DAC = (1, 'signal dacrom_ar           : dacrom_type := (', 'constant dacrom_ar         : dacrom_type := (')
EDITS = {
 # the DAC tables were signals with a value and no driver. ready_r idles at 1 by itself, not only by its initial value
 ('rtl/sn76489_audio.vhd', 'sn76489_audio_a5.vhd'): [DAC,
  (1, '         -- Wait for CE_n and WR_n.\n', "         -- Wait for CE_n and WR_n.\n         ready_x <= '1';\n")],
 # port_a_s and port_b_s had two drivers each and no reader; the core leaves io_a_i and io_b_i open
 ('rtl/ym2149_audio.vhd', 'ym2149_audio_a5.vhd'): [DAC,
  (1, "\tsignal port_a_s            : std_logic_vector(7 downto 0) := (others => 'Z');\n"
      "\tsignal port_b_s            : std_logic_vector(7 downto 0) := (others => 'Z');\n", ''),
  (1, '\t\t\tport_a_s        <= x"00";\n\t\t\tport_b_s        <= x"00";\n', ''),
  (1, "   port_a_s          <= (reg_file_ar(14) and io_a_i) when reg_file_ar(7)(6) = '1' else io_a_i;\n"
      "\tport_b_s          <= (reg_file_ar(15) and io_b_i) when reg_file_ar(7)(7) = '1' else io_b_i;\n", ''),
  (1, '\t; io_a_i             : in     std_logic_vector(7 downto 0)\n\t; io_b_i             : in     std_logic_vector(7 downto 0)\n',
      "\t; io_a_i             : in     std_logic_vector(7 downto 0) := (others => '1')\n"
      "\t; io_b_i             : in     std_logic_vector(7 downto 0) := (others => '1')\n")],
}
bad = 0
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for n, a, b in edits:
        got, t = t.count(a), t.replace(a, b)
        if got != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, got, a, n)); bad = 1
    # what no copy may hold: a signal with a value that nothing drives (a table), an instance without `entity`
    for s in re.findall(r'(?mi)^\s*signal\s+(\w+)\s*:[^;]*?:=', t):
        if not re.search(r'(?mi)\b%s\b\s*(?:\([^)\n]*\)\s*)*<=' % s, t):
            print('FAIL %s: signal %s has a value and no driver' % (dst, s)); bad = 1
    if re.search(r'(?mi):\s*work\.\w+\s*$', t):
        print('FAIL %s: an instance without entity' % dst); bad = 1
    t = '-- %s for the DE25-Nano: tb/de25/adam_vhdl.py holds the edits and checks this copy\n' % src + t
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv:
        open(p, 'w', newline='', encoding='latin-1').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok
# the build lists both copies, and neither original
q = open('de25/files_de25.qip').read()
for src, dst in EDITS:
    if '/' + src + ' ' in q or ' rtl/' + dst + ' ' not in q:
        print('FAIL de25/files_de25.qip: %s should be there, %s not' % (dst, src)); bad = 1
print('FAILED: adam_vhdl' if bad else 'PASSED: adam_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
