#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# VHDL has no preprocessor, so the DE25-Nano build has copies of two upstream files in de25/rtl/. Each copy must be its
# original with exactly the replacements below (de25/NOTES.md, "VHDL"). usage: tb/de25/cv_vhdl.py [--write]
import os
import sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
UNITS = 'clk_gen hor_vert ctrl cpuio addr_mux pattern sprite col_mux'.split()
# (how often the text occurs, upstream's text, the copy's)
EDITS = {
    # a direct entity instantiation names it with the word `entity`; Quartus 17 also takes it without
    ('rtl/vdp18/vdp18_core.vhd', 'de25/rtl/vdp18_core_a5.vhd'):
        [(1, ' : work.vdp18_%s\n' % u, ' : entity work.vdp18_%s\n' % u) for u in UNITS],
    # the line counter was loaded with a value that is not a constant in an asynchronous reset: loaded by the clock here
    ('rtl/vdp18/vdp18_hor_vert.vhd', 'de25/rtl/vdp18_hor_vert_a5.vhd'): [
        (1, '  counters: process (clk_i, reset_i, first_line_s)\n', '  counters: process (clk_i, reset_i)\n'),
        (1, '      cnt_hor_q  <= hv_first_pix_text_c;\n      cnt_vert_q <= first_line_s;\n',
            '      cnt_hor_q  <= hv_first_pix_text_c;\n'),
        (1, '        -- The vertical counter -----------------------------------------------\n'
            '        if cnt_vert_q = last_line_s then\n'
            '          cnt_vert_q <= first_line_s;\n'
            '        elsif vert_inc_s then\n'
            '          -- increment when horizontal counter is at trigger position\n'
            '          cnt_vert_q <= cnt_vert_q + 1;\n'
            '        end if;\n\n', ''),
        (1, '  end process counters;\n',
            '  end process counters;\n\n'
            '  -- The vertical counter: a reset lasts at least one edge of clk_i, which loads the first line.\n'
            '  vert_counter: process (clk_i)\n'
            '  begin\n'
            '    if clk_i\'event and clk_i = \'1\' then\n'
            '      if reset_i then\n'
            '        cnt_vert_q <= first_line_s;\n'
            '      elsif clk_en_5m37_i then\n'
            '        if cnt_vert_q = last_line_s then\n'
            '          cnt_vert_q <= first_line_s;\n'
            '        elsif vert_inc_s then\n'
            '          -- increment when horizontal counter is at trigger position\n'
            '          cnt_vert_q <= cnt_vert_q + 1;\n'
            '        end if;\n'
            '      end if;\n'
            '    end if;\n'
            '  end process vert_counter;\n')],
}
bad = 0
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read()
    for n, a, b in edits:
        if t.count(a) != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, t.count(a), a, n))
            bad = 1
        t = t.replace(a, b)
    t = '-- %s for the DE25-Nano: tb/de25/cv_vhdl.py holds the edits and checks this copy\n' % src + t
    if '--write' in sys.argv[1:]:
        open(dst, 'w', encoding='latin-1', newline='').write(t)
    ok = os.path.exists(dst) and open(dst, encoding='latin-1', newline='').read() == t
    print('%s %s = %s and its %d edits' % ('ok  ' if ok else 'FAIL', dst, src, len(edits)))
    bad |= not ok
# the build lists the copies and not the originals
qip = open('de25/files_de25.qip').read()
for src, dst in EDITS:
    if '../' + src in qip or dst[5:] not in qip:
        print('FAIL de25/files_de25.qip must list %s in place of %s' % (dst, src))
        bad = 1
print('%s: cv_vhdl' % ('FAILED' if bad else 'PASSED'))
sys.exit(bad)
