#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of the core's VHDL, as edits (VHDL has no preprocessor, so the DE10 build keeps the originals):
#   PIXEL   the 14 and 7 MHz clocks become enables on i_CLK_28, the CPU clock two enables on a 56 MHz clock; every edge
#           is counted, so a new one upstream fails here and not on the board (de25/NOTES.md, "Clocks")
#   EDIT    single replacements: the clock generator, the T80's x"7", mouse_scale's last arm and its result
# Lines keep their numbers, plus two for the header (not in zxnext_top). usage: python3 -I tb/de25/zxn_vhdl.py [--write] [--list]
import os
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


# clock name in the file -> (the clock it becomes, enable at its rising edge, enable at its falling edge)
P7 = ('i_CLK_28', 'i_CE_7R', 'i_CE_7F')
P14 = ('i_CLK_28', 'i_CE_14R', 'i_CE_14F')
CPU = ('i_CLK_56', 'i_CE_CPU_R', 'i_CE_CPU_F')
# file: (clocks, edges expected {clock: (rising, falling)}, single edits (text, replacement, how often))
FILES = {
    'rtl/zxnext.vhd': ({'i_CLK_7': P7, 'i_CLK_14': P14, 'i_CLK_CPU': CPU},
                       {'i_CLK_7': (4, 0), 'i_CLK_14': (8, 0), 'i_CLK_CPU': (6, 20)}, [
        ('      i_CLK_14             : in std_logic;', '      i_CE_14R, i_CE_14F   : in std_logic;', 1),
        ('      i_CLK_7              : in std_logic;', '      i_CE_7R, i_CE_7F     : in std_logic;', 1),
        ('      i_CLK_CPU            : in std_logic;', '      i_CLK_56, i_CE_CPU_R, i_CE_CPU_F : in std_logic;', 1),
        ('CLK_n       => i_CLK_CPU,', 'CLK_n => i_CLK_56, CE_R => i_CE_CPU_R, CE_F => i_CE_CPU_F,', 1),
        ('clk_i          => i_CLK_CPU,', 'clk_i => i_CLK_56, ce_r_i => i_CE_CPU_R, ce_f_i => i_CE_CPU_F,', 1),
        ('i_CLK_CPU         => i_CLK_CPU,', 'i_CLK_56 => i_CLK_56, i_CE_CPU_R => i_CE_CPU_R, i_CE_CPU_F => i_CE_CPU_F,', 1),   # im2_control
        ('i_CLK_CPU            => i_CLK_CPU,', 'i_CLK_56 => i_CLK_56, i_CE_CPU_R => i_CE_CPU_R,', 1),                          # peripherals
        ('clock_i        => i_CLK_CPU,', 'clock_i => i_CLK_56, ce_r_i => i_CE_CPU_R, ce_f_i => i_CE_CPU_F,', 1),               # spi_master
        ('i_CLK_7              => i_CLK_7,', 'i_CE_7R              => i_CE_7R,', 1),                                           # layer2
        ('clock_pixel_i        => i_CLK_7,', 'ce_pixel_r_i => i_CE_7R, ce_pixel_f_i => i_CE_7F,', 1),                          # sprites
        ('i_CLK_7                 => i_CLK_7,', 'i_CLK_28 => i_CLK_28, i_CE_7R => i_CE_7R, i_CE_7F => i_CE_7F,', 1),           # zxula
        ('i_CLK_14                => i_CLK_14,', 'i_CE_14R => i_CE_14R, i_CE_14F => i_CE_14F,', 1),
        ('i_CLK_CPU               => i_CLK_CPU,', 'i_CLK_56 => i_CLK_56, i_CE_CPU_R => i_CE_CPU_R,', 1),
        ('i_CLK_7            => i_CLK_7,', 'i_CE_7R            => i_CE_7R,', 1),                                               # zxula_timing
        # a net without a driver, which reads as 0; only an output that zxnext_top leaves open uses it
        ('   signal dma_mreq_n_d           : std_logic;', '', 1),
        ('dma_mreq_n and not dma_mreq_n_d when', 'dma_mreq_n when', 1)]),
    'rtl/video/zxula.vhd': ({'i_CLK_7': P7, 'i_CLK_14': P14, 'i_CLK_CPU': CPU},
                            {'i_CLK_7': (3, 3), 'i_CLK_14': (4, 1), 'i_CLK_CPU': (1, 0)}, [
        ('      i_CLK_7                 : in std_logic;', '      i_CLK_28, i_CE_7R, i_CE_7F : in std_logic;', 1),
        ('      i_CLK_14                : in std_logic;', '      i_CE_14R, i_CE_14F      : in std_logic;', 1),
        ('      i_CLK_CPU               : in std_logic;', '      i_CLK_56, i_CE_CPU_R    : in std_logic;', 1)]),
    'rtl/video/zxula_timing.vhd': ({'i_CLK_7': P7}, {'i_CLK_7': (16, 0)}, [
        ('      i_CLK_7            : in std_logic;', '      i_CE_7R            : in std_logic;', 1)]),
    'rtl/video/layer2.vhd': ({'i_CLK_7': P7}, {'i_CLK_7': (3, 0)}, [
        ('      i_CLK_7                 : in std_logic;', '      i_CE_7R                 : in std_logic;', 1)]),
    'rtl/video/sprites.vhd': ({'clock_pixel_i': ('clock_master_i', 'ce_pixel_r_i', 'ce_pixel_f_i')}, {'clock_pixel_i': (2, 1)}, [
        ('      clock_pixel_i     : in  std_logic;', '      ce_pixel_r_i, ce_pixel_f_i : in std_logic;', 1)]),
    'rtl/cpu/t80na.vhd': ({'CLK_n': ('CLK_n', 'CE_R', 'CE_F')}, {'CLK_n': (4, 6)}, [
        ('      CLK_n    : in    std_logic;', '      CLK_n, CE_R, CE_F : in std_logic;', 1),
        ('CLK_n => CLK_n,', 'CLK_n => CLK_n, CE_R => CE_R,', 1)]),
    'rtl/cpu/t80n_pack.vhd': ({}, {}, [
        ('      RESET_n     : in std_logic;\n      CLK_n    : in std_logic;', '      RESET_n     : in std_logic;\n      CLK_n, CE_R : in std_logic;', 1),
        ('   signal Z80N_seq_s    : Z80N_seq;', '', 1)]),            # a signal in a package, which nothing uses
    'rtl/cpu/t80n.vhd': ({'CLK_n': ('CLK_n', 'CE_R', None)}, {'CLK_n': (8, 0)}, [
        ('      CLK_n    : in std_logic;', '      CLK_n, CE_R : in std_logic;', 1),
        # `and` of 9 bits and 4 is refused (13825); Quartus 17 pairs them from the right and clears bits 8..4
        ('ioq := (ioq and x"7") xor (\'0\'&BusA);', 'ioq := ("000000" & ioq(2 downto 0)) xor (\'0\'&BusA);', 1)]),
    'rtl/device/dma.vhd': ({'clk_i': ('clk_i', 'ce_r_i', 'ce_f_i')}, {'clk_i': (2, 3)}, [
        ('      clk_i          : in std_logic;', '      clk_i, ce_r_i, ce_f_i : in std_logic;', 1)]),
    'rtl/serial/spi_master.vhd': ({'clock_i': ('clock_i', 'ce_r_i', 'ce_f_i')}, {'clock_i': (1, 3)}, [
        ('      clock_i        : in std_logic;', '      clock_i, ce_r_i, ce_f_i : in std_logic;', 1)]),
    # -1 is not a natural: Pro drops its top bit or refuses it, a simulator stops
    'rtl/serial/fifop.vhd': ({}, {}, [
        ('   signal wr_addr    : std_logic_vector(DEPTH_BITS-1 downto 0);\n',
         '   signal wr_addr    : std_logic_vector(DEPTH_BITS-1 downto 0); constant ONES : std_logic_vector(DEPTH_BITS-1 downto 1) := (others => \'1\');\n', 1),
        ("std_logic_vector(to_unsigned(-1,stored'length-1))", 'ONES', 1)]),
    'rtl/device/im2_control.vhd': ({'i_CLK_CPU': CPU}, {'i_CLK_CPU': (3, 1)}, [
        ('      i_CLK_CPU         : in std_logic;', '      i_CLK_56, i_CE_CPU_R, i_CE_CPU_F : in std_logic;', 1)]),
    'rtl/device/im2_device.vhd': ({'i_CLK_CPU': CPU}, {'i_CLK_CPU': (1, 0)}, [
        ('      i_CLK_CPU         : in std_logic;', '      i_CLK_56, i_CE_CPU_R : in std_logic;', 1)]),
    'rtl/device/im2_peripheral.vhd': ({'i_CLK_CPU': CPU}, {}, [
        ('      i_CLK_CPU               : in std_logic;', '      i_CLK_56, i_CE_CPU_R    : in std_logic;', 1),
        ('i_CLK_CPU         => i_CLK_CPU,', 'i_CLK_56 => i_CLK_56, i_CE_CPU_R => i_CE_CPU_R,', 1)]),
    'rtl/device/peripherals.vhd': ({'i_CLK_CPU': CPU}, {}, [
        ('      i_CLK_CPU            : in std_logic;', '      i_CLK_56, i_CE_CPU_R : in std_logic;', 1),
        ('i_CLK_CPU               => i_CLK_CPU,', 'i_CLK_56 => i_CLK_56, i_CE_CPU_R => i_CE_CPU_R,', 1)]),
    'rtl/mister/zxnext_top.vhd': ({'CLK_7': P7, 'CLK_14': P14, 'CLK_CPU': CPU}, {}, [
        ('\t\tCLK_14            : in  std_logic;\n\t\tCLK_7             : in  std_logic;\n',
         '\t\tCLK_56            : in  std_logic;   -- twice CLK_28, from the same PLL: every edge of CLK_28 is a rising edge here\n', 1),
        ('   signal CLK_CPU                : std_logic;\n   signal q0                     : std_logic;\n'
         '   signal q0_enable              : std_logic;\n   signal q1                     : std_logic;\n'
         '   signal q1_enable              : std_logic;\n   \n',
         '   signal i0_n, q0_n, q1_n, cpu_n   : std_logic;\n   signal q0, q1                    : std_logic := \'0\';\n'
         '   signal q0_enable, q1_enable      : std_logic := \'0\';\n   signal t28, t56, at_rise         : std_logic := \'0\';\n'
         '   signal cpu                       : std_logic := \'1\';\n'
         '   signal ce_7r, ce_7f, ce_14r, ce_14f, ce_cpu_r, ce_cpu_f : std_logic;\n', 1),
        ('   signal CLK_i0                 : std_logic;', '   signal CLK_i0                 : std_logic := \'0\';', 1),
        ('   signal clk_28_div             : std_logic_vector(17 downto 0);',
         '   signal clk_28_div             : std_logic_vector(17 downto 0) := (others => \'0\');', 1),
        ('\t\t\twhen "11" =>\n\t\t\t\tif off <= X"F8"', '\t\t\twhen others =>\n\t\t\t\tif off <= X"F8"', 1),
        # `others` has no width in a function whose result has none: VHDL refuses it
        ("\t\treturn (others => '0');\n\tend function;", '\t\treturn X"00";\n\tend function;', 1),
        # the CPU clock's own register: the same rules, with the next value named so that the enables use one text
        ('\tprocess (CLK_28)\n\tbegin\n\t\tif rising_edge(CLK_28) then\n\t\t\tcase(zxn_cpu_speed2) is\n',
         '\tprocess (CLK_i0, zxn_cpu_speed2, clk_28_div, zxn_clock_lsb, zxn_clock_contend)\n\tbegin\n\t\t\ti0_n <= CLK_i0;\n\t\t\tcase(zxn_cpu_speed2) is\n', 1),
        ('\t\t\t\t\t\t\tCLK_i0 <= \'0\';', '\t\t\t\t\t\t\ti0_n <= \'0\';', 1),
        ('\t\t\t\t\t\t\tCLK_i0 <= \'1\';', '\t\t\t\t\t\t\ti0_n <= \'1\';', 1),
        ('\t\t\t\t\tCLK_i0 <= clk_28_div(1);', '\t\t\t\t\ti0_n <= clk_28_div(1);', 1),
        ('\t\t\t\t\tCLK_i0 <= clk_28_div(0);', '\t\t\t\t\ti0_n <= clk_28_div(0);', 1),
        ('\t\t\tend case;\n\t\t\t\n\t\t\tif clk_28_div(1 downto 0) = "11" then\n\t\t\t\tzxn_cpu_speed2 <= zxn_cpu_speed;\n\t\t\tend if;\n\t\tend if;\n\tend process;\n',
         '\t\t\tend case;\n\tend process;\n\n\tprocess (CLK_28)\n\tbegin\n\t\tif rising_edge(CLK_28) then\n\t\t\tCLK_i0 <= i0_n;\n\t\t\tt28 <= not t28;\n'
         '\t\t\tif clk_28_div(1 downto 0) = "11" then\n\t\t\t\tzxn_cpu_speed2 <= zxn_cpu_speed;\n\t\t\tend if;\n\t\tend if;\n\tend process;\n', 1),
        ('''   process(q1, CLK_i0)
   begin
       if (q1 = '1') then
           q0_enable <= '0';
       elsif falling_edge(CLK_i0) then
           q0_enable <= '1';
       end if;
   end process;
   
   process(q0, CLK_28)
   begin
       if (q0 = '1') then
           q1_enable <= '0';
       elsif falling_edge(CLK_28) then
           q1_enable <= '1';
       end if;
   end process;

   q0 <= not (zxn_cpu_speed(1) and zxn_cpu_speed(0)) and q0_enable when rising_edge(CLK_i0);
   q1 <=     (zxn_cpu_speed(1) and zxn_cpu_speed(0)) and q1_enable when rising_edge(CLK_28);

   CLK_CPU <= CLK_i0 when q0 = '1' else CLK_28 when q1 = '1' else '1';
''', '''   -- upstream's CLK_CPU, sampled after each edge of CLK_56, and its edges as enables (de25/NOTES.md, "The CPU clock")
   at_rise <= not (t28 xor t56);   -- the coming edge of CLK_56 is a rising edge of CLK_28
   q0_n <= not (zxn_cpu_speed(1) and zxn_cpu_speed(0)) and q0_enable when CLK_i0 = '0' and i0_n = '1' else q0;
   q1_n <=     (zxn_cpu_speed(1) and zxn_cpu_speed(0)) and q1_enable;
   cpu_n <= (i0_n or not q0_n) when at_rise = '1' else ((q0 and CLK_i0) or not (q0 or q1));
   ce_cpu_r <= cpu_n and not cpu;
   ce_cpu_f <= cpu and not cpu_n;
   process(CLK_56)
   begin
       if rising_edge(CLK_56) then
           t56 <= t28;
           cpu <= cpu_n;
           if at_rise = '1' then
               q0 <= q0_n;
               q1 <= q1_n;
               if q1_n = '1' then
                   q0_enable <= '0';
               elsif CLK_i0 = '1' and i0_n = '0' then
                   q0_enable <= '1';
               end if;
               if q0_n = '1' then
                   q1_enable <= '0';
               end if;
           else
               q1_enable <= not q0;
           end if;
       end if;
   end process;
''', 1),
        ('   -- Clock Enables\n', '   -- Clock Enables: the edges of upstream\'s CLK_7 and CLK_14 on CLK_28\n', 1),
        ('   clk_28_div <= clk_28_div + 1 when rising_edge(CLK_28);\n   \n',
         '   clk_28_div <= clk_28_div + 1 when rising_edge(CLK_28);\n'
         '   ce_7r  <= \'1\' when clk_28_div(1 downto 0) = "00" else \'0\';\n'
         '   ce_7f  <= \'1\' when clk_28_div(1 downto 0) = "10" else \'0\';\n'
         '   ce_14r <= not clk_28_div(0);\n   ce_14f <= clk_28_div(0);\n\n', 1),
        ('      i_CLK_14             => CLK_14,\n      i_CLK_7              => CLK_7,\n      i_CLK_CPU            => CLK_CPU,\n',
         '      i_CE_14R => ce_14r, i_CE_14F => ce_14f,\n      i_CE_7R => ce_7r, i_CE_7F => ce_7f,\n'
         '      i_CLK_56 => CLK_56, i_CE_CPU_R => ce_cpu_r, i_CE_CPU_F => ce_cpu_f,\n', 1)]),
}
total = {}
qip = open('de25/files_de25.qip').read()
for src, (clocks, want, edits) in FILES.items():
    dst = 'de25/rtl/%s_a5.vhd' % os.path.basename(src)[:-4]
    t = open(src, 'rb').read().decode('latin-1').replace('\r\n', '\n')
    lines = t.count('\n')
    for a, b, n in edits:
        if t.count(a) != n:
            fail('%s: %d of %r, wanted %d' % (src, t.count(a), a, n))
        t = t.replace(a, b)
    if t.count('\n') != lines and not src.endswith('zxnext_top.vhd'):
        fail('%s: the edits change the number of lines (%d to %d)' % (src, lines, t.count('\n')))
    out = []
    got = {c: [0, 0] for c in want}
    for num, line in enumerate(t.split('\n'), 1):
        code, dash, note = line.partition('--')
        for c, (clk, rise, fall) in clocks.items():
            for k, (name, lvl, ce) in enumerate((('rising', '1', rise), ('falling', '0', fall))):
                p = r"\b%s_edge\s*\(\s*%s\s*\)|\b%s'event\s+and\s+%s\s*=\s*'%s'" % (name, c, c, c, lvl)
                code, n = re.subn(p, 'rising_edge(%s) and %s = \'1\'' % (clk, ce), code)
                if n:
                    got[c][k] += n
                    if '--list' in sys.argv:
                        print('%s:%d %s %s -> %s, %s' % (src, num, c, name, clk, ce))
            code = re.sub(r'(\bprocess\s*\([^)]*?)\b%s\b' % c, lambda m: m.group(1) + clk, code)
            if re.search(r'(?<!\.)\b%s\b' % c, code) and c != clk:
                fail('%s:%d: %s is left: %s' % (src, num, c, code.strip()))
        out.append(code + dash + note)
    for c, w in want.items():
        if tuple(got[c]) != w:
            fail('%s: %s has %s rising and falling edges, wanted %s' % (src, c, tuple(got[c]), w))
        k = 'CPU' if clocks[c] is not P7 and clocks[c] is not P14 and c != 'clock_pixel_i' else 'pixel'
        total[k] = total.get(k, 0) + sum(got[c])
    t = ('-- %s for the DE25-Nano. Do not edit: tb/de25/zxn_vhdl.py holds the edits, writes this copy\n'
         '-- and checks it. The clocks that are now enables: de25/NOTES.md, "Clocks".\n' % src) + '\n'.join(out)
    if '--write' in sys.argv:
        open(dst, 'w', newline='', encoding='latin-1').write(t)
    if not os.path.exists(dst) or open(dst, newline='', encoding='latin-1').read() != t:
        fail('%s is not %s with its edits' % (dst, src))
    if ' ../%s ' % src in qip or ' rtl/%s ' % os.path.basename(dst) not in qip:
        fail('de25/files_de25.qip: %s belongs there, %s does not' % (dst, src))
if total != {'CPU': 59, 'pixel': 45}:
    fail('edges in all: %s, wanted 59 of the CPU clock and 45 of the pixel clocks' % total)
print('%s: zxn_vhdl, %d copies, edges %s' % ('FAILED' if fails else 'PASSED', len(FILES), total))
sys.exit(1 if fails else 0)
