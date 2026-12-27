#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files, as edits: each de25/rtl/*_a5.vhd must be its original with exactly the
# replacements below (de25/NOTES.md, "VHDL copies"). VHDL has no preprocessor, so the DE10 build keeps the originals.
# usage: tb/de25/coleco_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

def ent(n):   # n instances `label : work.NAME` get the keyword `entity`
    return (n, re.compile(r'(?m)^(\s*\w+\s*: )work\.(\w+)[ \t]*$'), r'\1entity work.\2')
def pragma(n, keep=False):   # n simulation-only regions: dropped, or (keep) only their two comment lines are
    if keep:
        return (2 * n, re.compile(r'(?m)^ *-- pragma translate_(?:off|on)\n'), '')
    return (n, re.compile(r'(?ms)^ *-- pragma translate_off\n.*?^ *-- pragma translate_on\n'), '')

CTRL_OUT = '''    int_n_o <= not (int(1) or int(2));

    d_o <= nand_o(idx_v) &           -- quadrature information
           ctrl_p6_i(idx_v) &
           ctrl_p7_i(idx_v) &
           nand_i2(idx_v) &          -- quadrature information
           ctrl_p3_i(idx_v) &
           ctrl_p2_i(idx_v) &
           ctrl_p4_i(idx_v) &
           ctrl_p1_i(idx_v);
'''
EDITS = {
 # `and` of 9 and 4 bits is refused; Quartus 17 pairs them from the right and clears bits 8..4
 ('rtl/T80/T80.vhd', 'T80_a5.vhd'): [ent(3), (1, 'ioq := (ioq and x"7") xor', 'ioq := (ioq and "000000111") xor')],
 # a clock enable made in the port map gets a signal
 ('rtl/T80/T80pa.vhd', 'T80pa_a5.vhd'): [ent(1),
  (1, '\tsignal CEN_pol\t\t\t: std_logic;\n', '\tsignal CEN_pol\t\t\t: std_logic;\n\tsignal CEN_cpu\t\t\t: std_logic;\n'),
  (1, '\tBUSAK_n <= BUSAK;\n', '\tBUSAK_n <= BUSAK;\n\tCEN_cpu <= CEN_p and not CEN_pol;\n'),
  (1, 'CEN     => CEN_p and not CEN_pol,', 'CEN     => CEN_cpu,')],
 # the access logger goes; port map expressions get signals; plain vectors at the Verilog boundary; and WZ's two bytes,
 # which ss_cpu_rd saves low byte first at 27, go back in that order (upstream loads them swapped)
 ('rtl/cv_console.vhd', 'cv_console_a5.vhd'): [pragma(3), ent(9),
  (1, 'audio_o         : out unsigned(13 downto 0)', 'audio_o         : out std_logic_vector(13 downto 0)'),
  (1, 'audio_o <= psg_a_audio_s + psg_b_audio_s;', 'audio_o <= std_logic_vector(psg_a_audio_s + psg_b_audio_s);'),
  (1, '  signal ss_wr_psga_s     : std_logic;\n', '  signal ss_wr_psga_s     : std_logic;\n'
      '  signal ss_wz_s          : std_logic_vector(15 downto 0);\n  signal ss_nmi_s         : std_logic;\n'
      '  signal ay_bdir_s        : std_logic;\n  signal ay_bc_s          : std_logic;\n'),
  (1, "\n  vdd_s <= '1';\n", "\n  vdd_s <= '1';\n  ss_wz_s   <= ss_cpu_q(28) & ss_cpu_q(27);\n  ss_nmi_s  <= ss_cpu_q(29)(0);\n"
      '  ay_bdir_s <= not ay_addr_we_n_s or not ay_data_we_n_s;\n  ay_bc_s   <= not ay_addr_we_n_s or not ay_data_rd_n_s;\n'),
  (1, 'SS_WZ_i    => ss_cpu_q(27) & ss_cpu_q(28),', 'SS_WZ_i    => ss_wz_s,'),
  (1, 'SS_NMI_i   => ss_cpu_q(29)(0),', 'SS_NMI_i   => ss_nmi_s,'),
  (1, 'bdir_i      => not ay_addr_we_n_s or not ay_data_we_n_s,', 'bdir_i      => ay_bdir_s,'),
  (1, 'bc_i        => not ay_addr_we_n_s or not ay_data_rd_n_s,', 'bc_i        => ay_bc_s,')],
 # the two registers keep their power-up 0 as a declared value; only the pragmas and the Quartus II attribute go
 ('rtl/cv_por.vhd', 'cv_por_a5.vhd'): [pragma(2, True),
  (1, re.compile(r'(?m)^ *attribute altera_attribute : string;\n(?:^ *attribute altera_attribute of .*\n){2}'), '')],
 # one process held both the read multiplexer and the clocked spinner logic: two processes, the same statements
 ('rtl/cv_ctrl.vhd', 'cv_ctrl_a5.vhd'): [
  (1, 'ctrl_read: process (clk_i, a1_i, nand_o,', 'ctrl_read: process (a1_i, nand_o,'),
  (1, '    end loop;\n' + CTRL_OUT + '  end process ctrl_read;\n', '      end loop;\n    end if;\n  end process ctrl_move;\n'),
  (1, '        nand_o(idx) <= not (nand_i1(idx) and nand_i2(idx));\n        if rising_edge(clk_i) then\n',
      '        nand_o(idx) <= not (nand_i1(idx) and nand_i2(idx));\n    end loop;\n' + CTRL_OUT + '  end process ctrl_read;\n\n'
      '  ctrl_move: process (clk_i)\n  begin\n    if rising_edge(clk_i) then\n      for idx in 1 to 2 loop\n'),
  (1, "                rctimer(idx) <= rctimer(idx) - 1;\n            end if;\n          end if;\n        end if;\n",
      "                rctimer(idx) <= rctimer(idx) - 1;\n            end if;\n          end if;\n")],
 ('rtl/vdp18/vdp18_core.vhd', 'vdp18_core_a5.vhd'): [ent(8)],
 ('rtl/vdp18/vdp18_ctrl.vhd', 'vdp18_ctrl_a5.vhd'): [pragma(2)],
 # an asynchronous reset to a signal's value (a constant one) becomes a reset to the constant
 ('rtl/vdp18/vdp18_hor_vert.vhd', 'vdp18_hor_vert_a5.vhd'): [
  (1, 'counters: process (clk_i, reset_i, first_line_s)', 'counters: process (clk_i, reset_i)'),
  (1, '      cnt_hor_q  <= hv_first_pix_text_c;\n      cnt_vert_q <= first_line_s;\n',
      '      cnt_hor_q  <= hv_first_pix_text_c;\n      if is_pal_g = 1 then\n        cnt_vert_q <= hv_first_line_pal_c;\n'
      '      else\n        cnt_vert_q <= hv_first_line_ntsc_c;\n      end if;\n')],
 # the DAC tables were signals with a value and no driver. ready_r idles at 1 by itself, not only by its initial value
 ('rtl/sn76489_audio.vhd', 'sn76489_audio_a5.vhd'): [
  (1, 'signal dacrom_ar           : dacrom_type := (', 'constant dacrom_ar         : dacrom_type := ('),
  (1, '         -- Wait for CE_n and WR_n.\n', "         -- Wait for CE_n and WR_n.\n         ready_x <= '1';\n")],
 ('rtl/ym2149_audio.vhd', 'ym2149_audio_a5.vhd'): [
  (1, 'signal dacrom_ar           : dacrom_type := (', 'constant dacrom_ar         : dacrom_type := (')],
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
    for pat in (r'(?i)pragma\s+translate', r'(?m):\s*work\.\w+\s*$'):
        if re.search(pat, t):
            print('FAIL %s: %s is left' % (dst, pat)); bad = 1
    t = '-- %s for the DE25-Nano: tb/de25/coleco_vhdl.py holds the edits and checks this copy\n' % src + t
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
print('FAILED: coleco_vhdl' if bad else 'PASSED: coleco_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
