#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files, as edits: each de25/rtl/*_a5.vhd must be its original with exactly the
# replacements below (de25/NOTES.md, "VHDL copies"). VHDL has no preprocessor, so the DE10 build keeps the originals.
# usage: tb/de25/svi_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

def ent(n):   # n instances `label : work.NAME` get the keyword `entity`
    return (n, re.compile(r'(?m)^(\s*\w+\s*: )work\.(\w+)[ \t]*$'), r'\1entity work.\2')
def pragma(n, keep=False):   # n simulation-only regions: dropped, or (keep) only their two comment lines are
    if keep:
        return (2 * n, re.compile(r'(?m)^ *-- pragma translate_(?:off|on)\n'), '')
    return (n, re.compile(r'(?ms)^ *-- pragma translate_off\n.*?^ *-- pragma translate_on\n'), '')

M1_WAIT = '''  -- The two 74LS74 of the M1 wait state, on clk_i: upstream clocks them with clk_en_3m58_p_s and presets one from the other
  m1_wait: process (clk_i)
  begin
    if rising_edge(clk_i) then
      if clk_en_3m58_p_s = '1' then
        m1_wait_q <= wait_n_s;
        if wait_n_s = '0' or m1_wait_q = '0' then
          wait_n_s <= '1';
        else
          wait_n_s <= m1_n_s;
        end if;
      end if;
    end if;
  end process m1_wait;
'''
EDITS = {
 # dead signals and the old logger go; the M1 wait on the clock; port map expressions get signals; jt49_bus's own spelling
 ('rtl/cv_console.vhd', 'cv_console_a5.vhd'): [pragma(1), ent(5),
  (1, re.compile(r'(?m)^--  -- pragma translate_off\n--  file logfile.*\n--  -- pragma translate_on\n\n'), ''),
  (1, re.compile(r'(?m)^  -- SN76489 signal\n  signal psg_ready_s .*\n  signal psg_audio_s .*\n\n'), ''),
  (1, re.compile(r'(?m)^  signal audio_mix  .*\n\n'), ''),
  (1, re.compile(r'(?m)^  signal psg_we_n_s  .*\n'), ''),
  (1, '  signal wait_n_s         : std_logic;\n', "  signal wait_n_s         : std_logic := '1';\n"),
  (1, '  signal m1_wait_q        : std_logic;\n', "  signal m1_wait_q        : std_logic := '1';\n"),
  (1, re.compile(r'(?ms)^  component ls74 IS\n.*?^  end component;\n'), ''),
  (1, re.compile(r'(?ms)^  ls74_inst : ls74\n.*?^      q   => m1_wait_q\n  \);\n'), M1_WAIT),
  (1, '  signal vdd_s            : std_logic;\n', '  signal vdd_s            : std_logic;\n'
      '  signal reset_s          : std_logic;\n  signal ay_bc1_s         : std_logic;\n'
      '  signal ay_bdir_s        : std_logic;\n  signal joy_dir_s        : std_logic_vector( 7 downto 0);\n'
      '  signal joy_fire_s       : std_logic_vector( 1 downto 0);\n  signal porta_s          : std_logic_vector( 7 downto 0);\n'),
  (1, "\n  vdd_s <= '1';\n", "\n  vdd_s <= '1';\n  reset_s    <= not reset_n_s;\n"
      '  ay_bc1_s   <= not ay_addr_we_n_s or not ay_data_rd_n_s;\n  ay_bdir_s  <= not ay_addr_we_n_s or not ay_data_we_n_s;\n'
      '  joy_dir_s  <= joy1_i(3 downto 0) & joy0_i(3 downto 0);\n  joy_fire_s <= joy1_i(4) & joy0_i(4);\n'
      '  porta_s    <= svi_tap_i & tape_ready_n_i & joy_fire_s & "1111";\n'),
  (1, 'bc1 => not ay_addr_we_n_s or not ay_data_rd_n_s,', 'bc1 => ay_bc1_s,'),
  (1, 'bdir => not ay_addr_we_n_s or not ay_data_we_n_s,', 'bdir => ay_bdir_s,'),
  (1, 'IOA_In => joy1_i(3 downto 0) & joy0_i(3 downto 0), \n', 'IOA_in => joy_dir_s,\n'),
  (1, 'rst         => not reset_n_s,', 'rst         => reset_s,'),
  (1, 'porta_din => svi_tap_i & tape_ready_n_i & joy1_i(4) & joy0_i(4) &"1111",', 'porta_din => porta_s,'),
  (1, 'joyfire         => joy1_i(4) & joy0_i(4),', 'joyfire         => joy_fire_s,'),
  (1, 'IOA_In : IN', 'IOA_in : IN'), (1, 'IOA_Out : OUT', 'IOA_out : OUT'),
  (1, 'IOB_In : IN', 'IOB_in : IN'), (1, 'IOB_Out : OUT', 'IOB_out : OUT'),
  (1, 'IOB_Out => ay_latch_b_s', 'IOB_out => ay_latch_b_s'), (1, "IOB_In => (others => '1')", "IOB_in => (others => '1')")],
 # the two registers keep their power-up 0 as a declared value; only the pragmas and the Quartus II attribute go
 ('rtl/cv_por.vhd', 'cv_por_a5.vhd'): [pragma(2, True),
  (1, re.compile(r'(?m)^ *attribute altera_attribute : string;\n(?:^ *attribute altera_attribute of .*\n){2}'), '')],
 ('rtl/vdp18/vdp18_core.vhd', 'vdp18_core_a5.vhd'): [ent(8)],
 ('rtl/vdp18/vdp18_ctrl.vhd', 'vdp18_ctrl_a5.vhd'): [pragma(2)],
 # the line counter was loaded with a value that is not a constant in an asynchronous reset: loaded by the clock here
 ('rtl/vdp18/vdp18_hor_vert.vhd', 'vdp18_hor_vert_a5.vhd'): [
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
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for n, a, b in edits:
        if isinstance(a, str):
            got, t = t.count(a), t.replace(a, b)
        else:
            t, got = a.subn(b, t)
        if got != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, got, a if isinstance(a, str) else a.pattern, n)); bad = 1
    # what no copy may hold any more
    for pat in (r'(?i)pragma\s+translate', r'(?m):\s*work\.\w+\s*$', r'(?i)\bls74\b'):
        if re.search(pat, t):
            print('FAIL %s: %s is left' % (dst, pat)); bad = 1
    t = '-- %s for the DE25-Nano: tb/de25/svi_vhdl.py holds the edits and checks this copy\n' % src + t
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
print('FAILED: svi_vhdl' if bad else 'PASSED: svi_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
