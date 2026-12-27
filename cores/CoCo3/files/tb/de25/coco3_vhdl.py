#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copy of an upstream VHDL file, as edits: de25/rtl/OVO_a5.vhd must be rtl/OVO.vhd with exactly the
# replacements below (de25/NOTES.md, "The overlay"). VHDL has no preprocessor, so the DE10 build keeps the original.
# usage: tb/de25/coco3_vhdl.py [--write]   (check, or write the copy again after an upstream change)
import os, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
EDITS = {
 ('rtl/OVO.vhd', 'OVO_a5.vhd'): [
  # upstream's clock is the pixel clock, a register: here clk_sys with one enable a pixel
  ('    i_clk : IN  std_logic;\n', '    i_clk : IN  std_logic;\n    i_ce  : IN  std_logic; -- one rising edge of i_clk a pixel\n'),
  ('  in0s<=in0 WHEN rising_edge(i_clk);\n  in1s<=in1 WHEN rising_edge(i_clk);\n',
   "  Sample:PROCESS(i_clk) IS\n  BEGIN\n    IF rising_edge(i_clk) THEN\n      IF i_ce='1' THEN\n"
   '        in0s<=in0;\n        in1s<=in1;\n      END IF;\n    END IF;\n  END PROCESS Sample;\n'),
  ("      --IF i_en='1' THEN\n", "      IF i_ce='1' THEN\n"),
  ('      --END IF;\n    END IF;\n  END PROCESS Megamix;\n', '      END IF;\n    END IF;\n  END PROCESS Megamix;\n'),
  # a slice whose bounds move becomes five single bits; MOD 32 only bounds the index (hcpt < COLS*8 = 256 there)
  ('          char_v:=vin_v((hcpt/8)*5 TO (hcpt/8)*5+4);\n',
   '          FOR i IN 0 TO 4 LOOP\n            char_v(4-i):=vin_v(((hcpt/8) MOD 32)*5+i);\n          END LOOP;\n')],
}
bad = 0
q = open('de25/files_de25.qip').read()
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for a, b in edits:
        if t.count(a) != 1:
            print('FAIL %s: %d of %r, wanted 1' % (src, t.count(a), a)); bad = 1
        t = t.replace(a, b)
    t = '-- %s for the DE25-Nano: tb/de25/coco3_vhdl.py holds the edits and checks this copy\n' % src + t
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv:
        open(p, 'w', newline='', encoding='latin-1').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok
    if '/' + src + ' ' in q or ' rtl/' + dst + ' ' not in q:
        print('FAIL de25/files_de25.qip: %s should be there, %s not' % (dst, src)); bad = 1
print('FAILED: coco3_vhdl' if bad else 'PASSED: coco3_vhdl, %d copy' % len(EDITS))
sys.exit(bad)
