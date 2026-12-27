#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files, as edits: each de25/rtl/*_a5.vhd must be its original with exactly the
# replacements below (de25/NOTES.md, "The VHDL copies"). VHDL has no preprocessor, so the DE10 build keeps the originals.
# usage: tb/de25/oric_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

EN = ('NOT DSEL(1) and NOT DSEL(0)', 'NOT DSEL(1) and DSEL(0)', 'DSEL(1) and NOT DSEL(0)', 'DSEL(1) and DSEL(0)')
EDITS = {
 # colours are cleared by a register that equals the old decode (lCTR_H >= 49) in every clock, and cannot glitch at 31 -> 32
 ('rtl/ula.vhd', 'ula_a5.vhd'): [
  (1, "\tlRELOAD_SEL <= '1' when (lCTR_H >=  49) else '0';\n",
      "\tlRELOAD_SEL <= lRELOAD_R;\n"
      "\tu_reload: process(CLK_24, RESET_INT)\n\tbegin\n"
      "\t\tif (RESET_INT = '1') then\n\t\t\tlRELOAD_R <= '0';\n"
      "\t\telsif rising_edge(CLK_24) then\n\t\t\tif CLK_1_EN = '1' then\n"
      "\t\t\t\tif (lCTR_H >= 48) and (lCTR_H < 63) then\n\t\t\t\t\tlRELOAD_R <= '1';\n"
      "\t\t\t\telse\n\t\t\t\t\tlRELOAD_R <= '0';\n\t\t\t\tend if;\n"
      "\t\t\tend if;\n\t\tend if;\n\tend process;\n"),
  (1, '\tsignal lFREQ_SEL    : std_logic;',
      "\tsignal lRELOAD_R    : std_logic := '0';              -- its register\n\tsignal lFREQ_SEL    : std_logic;")],

 # port map expressions get signals; the sound goes out as std_logic_vector; open inputs read 1, as on the real chips
 ('rtl/oricatmos.vhd', 'oricatmos_a5.vhd'): [
  (8, re.compile(r'(?m)^(\s*(?:PSG_OUT\w*|MIX|A|B|C)\s*: OUT )UNSIGNED\b'), r'\1STD_LOGIC_VECTOR'),
  # names at the Verilog boundary spelled as the Verilog has them, whatever the tool makes of case
  (4, re.compile(r'(?m)^(\t\t\t)(MIX|A|B|C)(?= *: OUT STD_LOGIC_VECTOR)'), lambda m: m.group(1) + m.group(2).lower()),
  (1, '\t\tCLK_IN : IN STD_LOGIC;', '\t\tclk_in : IN STD_LOGIC;'),
  (1, '\tinst_microdisc : work.Microdisc\n', '\tinst_microdisc : ENTITY work.Microdisc\n'),
  (1, '\tSIGNAL RESETn : STD_LOGIC;\n', '\tSIGNAL RESETn : STD_LOGIC;\n'
      '\tSIGNAL RESET_sys : STD_LOGIC;\n\tSIGNAL RESETn_psg : STD_LOGIC;\n\tSIGNAL RESETn_md : STD_LOGIC;\n'
      '\tSIGNAL cpu_rdy : STD_LOGIC;\n\tSIGNAL cpu_irq_n : STD_LOGIC;\n'),
  (1, '\tRESETn <= (NOT RESET AND KEYB_RESETn);\n', '\tRESETn <= (NOT RESET AND KEYB_RESETn);\n'
      '\tRESET_sys <= NOT RESETn;\n\tRESETn_psg <= RESETn AND KEYB_RESETn;\n\tRESETn_md <= RESETn AND pll_locked;\n'
      '\tcpu_rdy <= NOT (cpu_halt OR save_halted_i);\n\tcpu_irq_n <= cpu_irq AND cont_irq;\n'),
  (1, 'Rdy => NOT (cpu_halt OR save_halted_i),', 'Rdy => cpu_rdy,'),
  (1, 'IRQ_n => cpu_irq AND cont_irq,', 'IRQ_n => cpu_irq_n,'),
  (1, 'reset       => RESETn AND KEYB_RESETn,', 'reset       => RESETn_psg,'),
  (2, 'reset => NOT RESETn,', 'reset => RESET_sys,'),
  (1, 'nRESET => RESETn AND pll_locked,', 'nRESET => RESETn_md,'),
  (2, '=> "ZZZZZZZZ",', '=> "11111111",'),
  (1, "\tvia_pb_in(5) <= 'Z';\n", "\tvia_pb_in(5) <= '1';\n")],

 # the enable's counter is 3 bits, as Quartus builds the range 0 to 5 that nothing wraps: 24 / 8 = 3 MHz
 ('rtl/microdisc.vhd', 'microdisc_a5.vhd'): [
  (1, '\t\t\tVARIABLE count : INTEGER RANGE 0 TO 5;\n', '\t\t\tVARIABLE count : UNSIGNED(2 DOWNTO 0) := "000";\n'),
  (1, '\t\t\t\tcount := 0;\n', '\t\t\t\tcount := "000";\n'),
  (1, '\t\t-- FDC clock enable: 24/6 = 4MHz\n', '\t\t-- FDC clock enable: 24/8 = 3 MHz, as on the DE10-Nano\n'),
  (4, 'reset => NOT nRESET,', 'reset => fdc_RESET,'),
  (4, 'rd => NOT fdc_nRE,', 'rd => fdc_RE,'),
  (4, 'wr => NOT fdc_nWE,', 'wr => fdc_WE,')] + [
  (1, 'io_en => NOT fdc_nCS and %s,' % e, 'io_en => fdc_EN(%d),' % i) for i, e in enumerate(EN)] + [
  (1, '\tSIGNAL fdc_nWE : STD_LOGIC;\n', '\tSIGNAL fdc_nWE : STD_LOGIC;\n\tSIGNAL fdc_RE : STD_LOGIC;\n\tSIGNAL fdc_WE : STD_LOGIC;\n'
      '\tSIGNAL fdc_RESET : STD_LOGIC;\n\tSIGNAL fdc_EN : STD_LOGIC_VECTOR(3 DOWNTO 0);\n'),
  (1, '\nBEGIN\n\tfdc1 : wd1793\n', '\nBEGIN\n\tfdc_RESET <= NOT nRESET;\n\tfdc_RE <= NOT fdc_nRE;\n\tfdc_WE <= NOT fdc_nWE;\n'
      + ''.join('\tfdc_EN(%d) <= NOT fdc_nCS and %s;\n' % x for x in enumerate(EN)) + '\n\tfdc1 : wd1793\n'),
  # what a program reads from the bits the real board leaves open
  (2, '& "-------";', '& "1111111";'),
  (1, 'DO <= "--------";', 'DO <= "11111111";'),
  (1, 'DO <= "ZZZZZZZZ";', 'DO <= "11111111";')],
}
bad = 0
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for n, a, b in edits:
        if isinstance(a, str):
            got, t = t.count(a), t.replace(a, b)
        else:
            t, got = a.subn(b, t)
        if got != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, got, a if isinstance(a, str) else a.pattern, n)); bad = 1
    # what no copy may hold any more
    code = re.sub(r'--.*', '', t)
    for pat in (r'(?im):\s*work\.\w+\s*$', r"'Z'|\"Z+\"|'-'|\"-+\"", r'(?i)=>\s*NOT\b', r'(?i)=>[^,\n]*\b(?:AND|OR)\b'):
        if re.search(pat, code):
            print('FAIL %s: %s is left: %r' % (dst, pat, re.search(pat, code).group(0))); bad = 1
    t = '-- %s for the DE25-Nano: tb/de25/oric_vhdl.py holds the edits and checks this copy\n' % src + t
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv:
        open(p, 'w', newline='', encoding='latin-1').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok
# the build lists every copy, and none of the originals
q = open('de25/files_de25.qip').read()
for src, dst in EDITS:
    if '/' + src + ' ' in q or ' rtl/' + dst + ' ' not in q:
        print('FAIL de25/files_de25.qip: %s should be there, %s not' % (dst, src)); bad = 1
print('FAILED: oric_vhdl' if bad else 'PASSED: oric_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
