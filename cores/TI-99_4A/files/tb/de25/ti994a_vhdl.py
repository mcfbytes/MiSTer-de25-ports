#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files, as edits: each de25/rtl/*_a5.vhd must be its original with exactly the
# replacements below (de25/NOTES.md, "VHDL copies"). VHDL has no preprocessor, so the DE10 build keeps the originals.
# usage: tb/de25/ti994a_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

def ent(n):   # n instances `label : work.NAME` get the keyword `entity`
    return (n, re.compile(r'(?m)^(\s*\w+\s*: )work\.(\w+)[ \t]*$'), r'\1entity work.\2')
def pragma(n, keep=False):   # n simulation-only regions: dropped, or (keep) only their two comment lines are
    if keep:
        return (2 * n, re.compile(r'(?m)^ *-- pragma translate_(?:off|on)\n'), '')
    return (n, re.compile(r'(?ms)^ *-- pragma translate_off\n.*?^ *-- pragma translate_on\n'), '')
def wide(n, short):   # n comparisons of the 16-bit CRU address with a two-digit constant get a 16-bit one
    return (n, "cpu_addr(15 downto 1) & '0' %s" % short, "cpu_addr(15 downto 1) & '0' %s" % short.replace('x"', 'x"00'))

EDITS = {
 ('fpga/src/ep994a.vhd', 'ep994a_a5.vhd'): [pragma(1), ent(4),
  # the Verilog parent drives a bit; the video chip below keeps its boolean
  (1, '\t\tis_pal_g         : in boolean\n', '\t\tis_pal_g         : in std_logic\n'),
  (1, '\t\tis_pal_g      => is_pal_g\n', '\t\tis_pal_g      => is_pal_s\n'),
  # tells Ti994a.sv that the pause has stopped the CPU (the NVRAM file's transfer waits for it)
  (1, '\t\tpause_i\t\t\t  : in std_logic;\n', '\t\tpause_i\t\t\t  : in std_logic;\n\t\tpaused_o\t\t  : out std_logic;\n'),
  # named signals for the port maps' expressions
  (1, '\nbegin\n', '''
	-- the DE25 copy's names for expressions in port maps
	signal is_pal_s         : boolean;
	signal vdp_rd_n_s       : std_logic;
	signal vdp_wr_n_s       : std_logic;
	signal tms9919_we_n_s   : std_logic;
	signal pcode_grom_mode_s : std_logic_vector(4 downto 0);
	signal cpu_ready_all_s  : std_logic;
	signal cpu_reset_n_s    : std_logic;
	signal floppy_drive_s   : std_logic_vector(3 downto 0);
	signal floppy_side_s    : std_logic;

begin

	is_pal_s          <= is_pal_g = '1';
	vdp_rd_n_s        <= not vdp_rd;
	vdp_wr_n_s        <= not vdp_wr;
	tms9919_we_n_s    <= not tms9919_we;
	pcode_grom_mode_s <= cpu_addr(5 downto 1) and "00001";
	cpu_ready_all_s   <= (speech_ready or not speech_i) and cpu_ready;
	cpu_reset_n_s     <= not cpu_reset;
	floppy_drive_s    <= '1' & not disk_sel(2 downto 0);
	floppy_side_s     <= not disk_side;
	paused_o          <= cpu_holda and pause_i;
'''),
  (1, '=> not vdp_rd,--', '=> vdp_rd_n_s,--'), (1, '=> not vdp_wr,--', '=> vdp_wr_n_s,--'),
  (2, '=> not tms9919_we,--', '=> tms9919_we_n_s,--'),
  (1, '=> cpu_addr(5 downto 1) and "00001",', '=> pcode_grom_mode_s,'),
  (1, '=> (speech_ready or not speech_i) and cpu_ready,', '=> cpu_ready_all_s,'),
  (1, '=> not cpu_reset,', '=> cpu_reset_n_s,'),
  (1, '=> "1"&not disk_sel(2 downto 0),', '=> floppy_drive_s,'),
  (1, '=> not disk_side,', '=> floppy_side_s,'),
  (1, '\tspeech : tispeechsyn\n', '\tspeech : entity work.tispeechsyn\n'),
  # three latches
  (1, "\tcpu_ram_d_o\t\t<= data_from_cpu when cpu_access='1' and MEM_n='0' and WE_n = '0';\n",
      '\tcpu_ram_d_o\t\t<= data_from_cpu;\n'),
  (1, "\t\t\t\t\t x\"001\" when cart_8k_banks(0) ='1';\n",
      "\t\t\t\t\t x\"001\" when cart_8k_banks(0) ='1' else\n\t\t\t\t\t x\"000\";\n"),
  (1, "else cru1100_regs(2) when myarcfdc_en = '1';\n", 'else cru1100_regs(2);\n'),
  (1, "else data_from_cpu(7 downto 0) when myarcfdc_en = '1';\n", 'else data_from_cpu(7 downto 0);\n'),
  # a bit that is not connected on the card reads as the default above, 1
  (1, 'cru_read_bit <= null; ', "cru_read_bit <= '1';  "),
  # the row number wraps in 3 bits (addresses 16 to 20 are rows 5 to 7); as an integer it would leave ki's range
  (1, 'ki := to_integer(unsigned(cpu_addr(3 downto 1))) - 3;', 'ki := to_integer(unsigned(cpu_addr(3 downto 1)) - 3);'),
  # equal widths in comparisons
  wide(1, '<= x"1C"'), wide(1, '>= x"16"'), wide(1, '<= x"3E"'), wide(1, '= x"36"'), wide(1, '>= x"20"'),
  (1, 'cpu_addr(14 downto 13)=x"3"', 'cpu_addr(14 downto 13)="11"')],
 # the state machine's reset is taken by the clock: it loaded hold, not a constant, asynchronously
 ('fpga/src/tms9900.vhd', 'tms9900_a5.vhd'): [
  (1, '\tprocess(clk, reset, hold) is\n', '\tprocess(clk) is\n'),
  (1, "\tbegin\n\t\tif reset = '1' then\n\t\t\tst <=", "\tbegin\n\t\tif rising_edge(clk) then\n\t\t\tif reset = '1' then\n\t\t\tst <="),
  (1, '\t\telse\n\t\t\tif rising_edge(clk) then\n', '\t\t\telse\n'),
  (1, '\t\t\tend if; -- rising_edge\n\t\tend if;\t\n', '\t\t\tend if; -- reset\n\t\tend if; -- rising_edge\n'),
  # IDLE answers hold too, as the chip does: the NVRAM file's transfer must not wait for an interrupt
  (1, "\t\t\t\t\t\t\tcruclk <= '0';\n\t\t\t\t\t\t\t-- see if we should escape idle",
      "\t\t\t\t\t\t\tcruclk <= '0';\n\t\t\t\t\t\t\tholda <= hold;\n\t\t\t\t\t\t\t-- see if we should escape idle"),
  (1, '\t\tp : OUT STD_LOGIC_VECTOR(35 DOWNTO 0)\n', '\t\tp : OUT STD_LOGIC_VECTOR(35 DOWNTO 0);\n\t\tdone : OUT STD_LOGIC\n'),
  (1, '\t\tp => mult_product);\n', '\t\tp => mult_product,\n\t\tdone => open);\n')],
 # Clk512kHz was a register used as a clock: the synthesiser runs on clk_i with an enable at that register's rising edge
 ('fpga/src/tms5220.vhd', 'tms5220_a5.vhd'): [
  (1, 'use IEEE.STD_LOGIC_MISC.ALL;\n', ''),
  (1, 'use work.LPC10_Speech_Synthetizer;\n\n', ''),
  (1, '\tsignal Clk512kHz   : std_logic;\n\tsignal ClkCounter  : unsigned(6 downto 0);\n',
      "\tsignal Clk512kHz   : std_logic := '0';\n\tsignal ClkCounter  : unsigned(6 downto 0) := (others => '0');\n"
      '\tsignal ce512       : std_logic;\n\tsignal start_speak_n : std_logic;\n\tsignal sample_v    : std_logic_vector(9 downto 0);\n'
      '\tsignal fifo_ptr    : unsigned(3 downto 0);\n\tsignal fifo_bits   : std_logic_vector(7 downto 0);\n'),
  (1, '\nbegin\n\nprocess(clk_i)\n', '''
begin

ce512         <= ClkCounter(6) and not Clk512kHz;	-- Clk512kHz rises at this edge of clk_i
start_speak_n <= not start_speaking;
sample_v      <= std_logic_vector(to_signed(SampleData, 10));
fifo_ptr      <= unsigned(in_fifo) - fifo_len(3 downto 0);
fifo_bits     <= databit and fifo(to_integer(fifo_ptr));

process(clk_i)
'''),
  (1, '\tcase std_logic_vector(to_signed(SampleData, 10))(9 downto 7) is\n', '\tcase sample_v(9 downto 7) is\n'),
  (1, '\t\t\t\taout_o <= to_signed(SampleData, 10)(7 downto 0);\n\t\t\tend case;\n--',
      '\t\t\t\taout_o <= signed(sample_v(7 downto 0));\n\t\t\tend case;\n--'),
  (1, 'process(Clk512kHz)\nbegin\n  if rising_edge(Clk512kHz) then\n\t\t\tclear_start_speaking <= start_speaking;\n  end if;\nend process;\n',
      'process(clk_i)\nbegin\n  if rising_edge(clk_i) then\n\t\tif ce512 = \'1\' then\n\t\t\tclear_start_speaking <= start_speaking;\n\t\tend if;\n'
      '  end if;\nend process;\n\n'
      '-- LastAdr was loaded with RomAdr by the asynchronous reset as well: the clock alone loads it here\n'
      'process(clk_i)\nbegin\n  if rising_edge(clk_i) then\n\t\t\tLastAdr <= RomAdr;\n  end if;\nend process;\n'),
  (1, '  SpeechSynth : LPC10_Speech_Synthetizer\n', '  SpeechSynth : entity work.LPC10_Speech_Synthetizer\n'),
  (1, '\t Clk512kHz   => Clk512kHz,\n\t StartSpeak  => not start_speaking, -- -N\n',
      '\t clk_i       => clk_i,\n\t ce512_i     => ce512,\n\t StartSpeak  => start_speak_n, -- -N\n'),
  (1, '\tprocess(clk_i, reset, RomAdr)\n', '\tprocess(clk_i, reset)\n'),
  (2, '\t\t\tLastAdr <= RomAdr;\n\t\t\t', '\t\t\t'),
  (1, "or_reduce(dummy)='1'", 'dummy /= "00"'), (1, "or_reduce(loadbit)='1'", 'loadbit /= x"00"'),
  (1, '\t\t\t\t\tex_bit <= or_reduce(databit and fifo(to_integer(unsigned(in_fifo)-unsigned(fifo_len))));\n',
      '\t\t\t\t\tif fifo_bits /= x"00" then ex_bit <= \'1\'; else ex_bit <= \'0\'; end if;\n')],
 ('fpga/src/plc10_speech_synthetizer.vhd', 'plc10_speech_synthetizer_a5.vhd'): [
  (1, '  Clk512kHz   : in std_logic;\n', '  clk_i       : in std_logic;\n  ce512_i     : in std_logic; -- one clk_i in 84: the rise of upstream\'s Clk512kHz\n'),
  (1, '  SampleData  : out integer range -512 to 511;\n', '  SampleData  : out integer range -512 to 511 := 0;\n'),
  (1, 'process(Clk512kHz)\nbegin\n  if rising_edge(Clk512kHz) then\n', "process(clk_i)\nbegin\n  if rising_edge(clk_i) then\n  if ce512_i = '1' then\n"),
  (1, '\n  end if;\nend process;\n\nend architecture;', '\n  end if; -- ce512_i\n  end if;\nend process;\n\nend architecture;')],
 ('fpga/src/tms6100.vhd', 'tms6100_a5.vhd'): [
  (1, 'use IEEE.STD_LOGIC_MISC.ALL;\n', ''),
  (1, '\nbegin\n\n\taddr_o <=', '\n\tsignal data_bits : std_logic_vector(7 downto 0);\n\nbegin\n\n\tdata_bits <= databit and data_i;\n\taddr_o <='),
  (1, '\t\t\t\tadd8_o <= or_reduce(databit and data_i);\n', '\t\t\t\tif data_bits /= x"00" then add8_o <= \'1\'; else add8_o <= \'0\'; end if;\n')],
 ('fpga/src/tispeechsyn.vhd', 'tispeechsyn_a5.vhd'): [
  (1, 'use work.tms5220;\nuse work.tms6100;\n\n', ''),
  (1, '  tms5220_b : tms5220\n', '  tms5220_b : entity work.tms5220\n'), (1, '  tms6100_b : tms6100\n', '  tms6100_b : entity work.tms6100\n'),
  (1, '\nbegin\n\tready_o <= not ready_n;\n', '\n  signal reset_s       : std_logic;\n\nbegin\n\treset_s <= not reset_n_i;\n\tready_o <= not ready_n;\n'),
  (2, 'reset     => not reset_n_i,', 'reset     => reset_s,')],
 # the two registers keep their power-up 0 as a declared value; only the pragmas and the Quartus II attribute go
 ('rtl/cv_por.vhd', 'cv_por_a5.vhd'): [pragma(2, True),
  (1, re.compile(r'(?m)^ *attribute altera_attribute : string;\n(?:^ *attribute altera_attribute of .*\n){2}'), '')],
 ('rtl/vdp18/vdp18_core.vhd', 'vdp18_core_a5.vhd'): [ent(8)],
 ('rtl/vdp18/vdp18_ctrl.vhd', 'vdp18_ctrl_a5.vhd'): [pragma(2)],
 # the line counter was loaded with a register's value in an asynchronous reset: loaded by the clock here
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
 ('rtl/sn76489/sn76489_clock_div.vhd', 'sn76489_clock_div_a5.vhd'): [pragma(1)],
 ('rtl/sn76489/sn76489_noise.vhd', 'sn76489_noise_a5.vhd'): [ent(1)],
 ('rtl/sn76489/sn76489_tone.vhd', 'sn76489_tone_a5.vhd'): [ent(1)],
 ('rtl/sn76489/sn76489_top.vhd', 'sn76489_top_a5.vhd'): [ent(6)],
}
# what no copy may hold any more
LEFT = (r'(?i)pragma\s+translate', r'(?m):\s*work\.\w+\s*$', r'(?i)or_reduce', r'(?i)std_logic_misc',
        r'(?i)edge\s*\(\s*clk512khz', r'(?i)<=\s*null', r'=>\s*(?:"1"\s*&|not\b)')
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
    code = re.sub(r'--[^\n]*', '', t)
    for pat in LEFT:
        if re.search(pat, t if 'pragma' in pat else code):
            print('FAIL %s: %s is left' % (dst, pat)); bad = 1
    t = '-- %s for the DE25-Nano: tb/de25/ti994a_vhdl.py holds the edits and checks this copy\n' % src + t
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
print('FAILED: ti994a_vhdl' if bad else 'PASSED: ti994a_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
