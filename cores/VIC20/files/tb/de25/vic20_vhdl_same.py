#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files (VHDL has no conditional text): each de25/rtl/*_a5.vhd named here must
# be its original with exactly the replacements below, and each original must be upstream's. Line ends are LF in the
# copies. The reasons are in de25/NOTES.md, "The VHDL copies". python3 and git only.
# usage: tb/de25/vic20_vhdl_same.py [--write] [BASE]   (--write makes the copies again; BASE default 4386b36)
import os
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
args = [a for a in sys.argv[1:] if a != '--write']
WRITE, BASE = '--write' in sys.argv, args[0] if args else '4386b36'
bad = edits = copies = 0


def fail(msg):
    global bad
    bad += 1
    print('FAIL ' + msg)


class F:
    def __init__(s, src, dst, what):
        s.src, s.dst = src, dst
        with open(src, 'rb') as fh:
            raw = fh.read()
        if subprocess.run(['git', 'show', '%s:%s' % (BASE, src)], stdout=subprocess.PIPE, check=True).stdout != raw:
            fail('%s is not %s\'s text' % (src, BASE))
        s.t = raw.decode('utf-8').replace('\r\n', '\n')
        s.head = '-- %s: %s for Quartus Prime Pro (the DE25-Nano build).\n-- %s\n' % (dst, src, what)

    def r(s, a, b, n=1):                 # every one of the N places that read A reads B
        global edits
        if s.t.count(a) != n:
            sys.exit('FAIL %s: %d of %r, wanted %d' % (s.src, s.t.count(a), a[:80], n))
        s.t = s.t.replace(a, b)
        edits += 1

    def cut(s, a, b, new=''):            # the text from A to the end of the next B becomes NEW
        global edits
        if s.t.count(a) != 1 or b not in s.t[s.t.index(a):]:
            sys.exit('FAIL %s: %r is not there once' % (s.src, a[:80]))
        i = s.t.index(a)
        s.t = s.t[:i] + new + s.t[s.t.index(b, i) + len(b):]
        edits += 1

    def first(s, a, b):                  # the text from A to the file's end moves before B
        global edits
        if s.t.count(a) != 1 or s.t.count(b) != 1:
            sys.exit('FAIL %s: %r or %r is not there once' % (s.src, a[:80], b[:80]))
        i = s.t.index(a)
        s.t = (s.t[:i].rstrip('\n') + '\n').replace(b, s.t[i:].strip('\n') + '\n\n' + b)
        edits += 1

    def save(s):
        global copies
        copies += 1
        if WRITE:
            with open(s.dst, 'w', encoding='utf-8', newline='') as fh:
                fh.write(s.head + s.t)
        with open(s.dst, encoding='utf-8', newline='') as fh:
            if fh.read() != s.head + s.t:
                fail('%s is not %s with the edits here' % (s.dst, s.src))
            else:
                print('ok   %s' % s.dst)


W = 'The changes and their reasons: de25/NOTES.md, "The VHDL copies"; tb/de25/vic20_vhdl_same.py checks them.'

# ---- the tape player: only its FIFO, an scfifo of 64 x 8 without show-ahead
f = F('rtl/c1530.vhd', 'de25/rtl/c1530_a5.vhd', W)
f.r('LIBRARY altera_mf;\nUSE altera_mf.all;\n\n', '')
f.cut('ARCHITECTURE SYN OF tap_fifo IS\n', 'END SYN;', '''ARCHITECTURE A5 OF tap_fifo IS

	COMPONENT snes_fifo_a5
	GENERIC (WIDTH : INTEGER; WIDTHU : INTEGER);
	PORT (
			clock	: IN STD_LOGIC ;
			aclr	: IN STD_LOGIC ;
			sclr	: IN STD_LOGIC ;
			data	: IN STD_LOGIC_VECTOR (WIDTH-1 DOWNTO 0);
			wrreq	: IN STD_LOGIC ;
			rdreq	: IN STD_LOGIC ;
			q	: OUT STD_LOGIC_VECTOR (WIDTH-1 DOWNTO 0);
			empty	: OUT STD_LOGIC ;
			full	: OUT STD_LOGIC ;
			usedw	: OUT STD_LOGIC_VECTOR (WIDTHU-1 DOWNTO 0)
	);
	END COMPONENT;

	SIGNAL fifo_q	: STD_LOGIC_VECTOR (7 DOWNTO 0);
	SIGNAL fifo_empty	: STD_LOGIC ;
	SIGNAL q_reg	: STD_LOGIC_VECTOR (7 DOWNTO 0) := (OTHERS => '0');

BEGIN
	empty <= fifo_empty;
	q     <= q_reg;

	-- the FIFO shows its next word; the register gives the original's delay (lpm_showahead OFF)
	fifo : snes_fifo_a5
	GENERIC MAP (WIDTH => 8, WIDTHU => 6)
	PORT MAP (
		clock => clock,
		aclr => aclr,
		sclr => '0',
		data => data,
		wrreq => wrreq,
		rdreq => rdreq,
		q => fifo_q,
		empty => fifo_empty,
		full => full,
		usedw => OPEN
	);

	PROCESS(clock) BEGIN
		IF rising_edge(clock) THEN
			IF rdreq = '1' AND fifo_empty = '0' THEN
				q_reg <= fifo_q;
			END IF;
		END IF;
	END PROCESS;

END A5;''')
# `entity work.tap_fifo` must be analysed before c1530 uses it: the FIFO moves to the top
f.first('\nLIBRARY ieee;\nUSE ieee.std_logic_1164.all;\n\nENTITY tap_fifo IS\n', 'library ieee;\n')
f.save()

# ---- the RAMs with a load port: `entity`, and named signals for the expressions in the port map
for name, en in (('1024x4', 'CLK_EN and NOT(ENn)'), ('1024x8', 'CLK_EN and NOT(ENn)'),
                 ('2048x8', 'CLK_EN and (NOT(EN1n) or NOT(EN2n))'), ('8192x8', 'CLK_EN and NOT(ENn)')):
    f = F('rtl/ram_conf_%s.vhd' % name, 'de25/rtl/ram_conf_%s_a5.vhd' % name, W)
    f.r('  signal conf_en_s : std_logic;\n', '  signal conf_en_s : std_logic;\n'
        '  signal ram_en_s  : std_logic;\n  signal ram_wr_s  : std_logic;\n  signal conf_wr_s : std_logic;\n')
    f.r('\tram: work.gen_dpram\n', '\tram_en_s  <= %s;\n\tram_wr_s  <= not WRn;\n\tconf_wr_s <= CONF_WR and conf_en_s;\n\n'
        '\tram: entity work.gen_dpram\n' % en)
    f.r('=> %s,' % en, '=> ram_en_s,')
    f.r('=> not WRn,', '=> ram_wr_s,')
    f.r('=> CONF_WR and conf_en_s\n', '=> conf_wr_s\n')
    f.save()

# ---- the machine: `entity`, whole vectors for the keyboard's sliced ports, named signals for expressions in port maps
f = F('rtl/vic20.vhd', 'de25/rtl/vic20_a5.vhd', W)
RAMEX = (('ramex0', '(ram_sel_l(1) and ram_sel_l(2) and ram_sel_l(3)) or not I_RAM_EXT(0) or not p2_h', 'c_rw_l or i_ram_ext_ro(0)'),
         ('ramex1', 'blk_sel_l(1) or not I_RAM_EXT(1) or not p2_h', 'c_rw_l or i_ram_ext_ro(1)'),
         ('ramex2', 'blk_sel_l(2) or not I_RAM_EXT(2) or not p2_h', 'c_rw_l or i_ram_ext_ro(2)'),
         ('ramex3', 'blk_sel_l(3) or not I_RAM_EXT(3) or not p2_h', 'c_rw_l or i_ram_ext_ro(3)'),
         ('cart', 'blk_sel_l(5) or not I_RAM_EXT(4) or not p2_h', 'c_rw_l  or i_ram_ext_ro(4)'))
VIA = (('via1_wen', 'c_addr(4) and not io_sel_l(0) and not c_rw_l'), ('via1_ren', 'c_addr(4) and not io_sel_l(0) and c_rw_l'),
       ('via2_wen', 'c_addr(5) and not io_sel_l(0) and not c_rw_l'), ('via2_ren', 'c_addr(5) and not io_sel_l(0) and c_rw_l'))
sig = 'signal via_reset          : std_logic;\nsignal rom_load           : std_logic;\n'
asg = '  -- named signals and whole vectors for the port maps below\n  via_reset <= not reset_l_sampled;\n  rom_load  <= not rom_std;\n'
for n, e in VIA:
    sig += 'signal %-19s: std_logic;\n' % n
    asg += '  %s <= %s;\n' % (n, e)
for n, e, w in RAMEX:
    sig += 'signal %-19s: std_logic;\nsignal %-19s: std_logic;\n' % (n + '_en_l', n + '_wr_l')
    asg += '  %s_en_l <= %s;\n  %s_wr_l <= %s;\n' % (n, e, n, w)
for n in ('via2_pb_in', 'kb_pai', 'kb_pao', 'kb_pbi', 'kb_pbo'):
    sig += 'signal %-19s: std_logic_vector(7 downto 0);\n' % n
asg += '''  via2_pb_in <= (joy(3) and keybd_col_in(7)) & keybd_col_in(6 downto 0);
  kb_pai <= keybd_row_out_s(0) & keybd_row_out_s(6 downto 1) & keybd_row_out_s(7);
  kb_pbi <= keybd_col_out_s(3) & keybd_col_out_s(6 downto 4) & keybd_col_out_s(7) & keybd_col_out_s(2 downto 0);
  keybd_row_in <= kb_pao(0) & kb_pao(6 downto 1) & kb_pao(7);
  keybd_col_in <= kb_pbo(3) & kb_pbo(6 downto 4) & kb_pbo(7) & kb_pbo(2 downto 0);
'''
f.r('signal motor              : std_logic;\n\nbegin\n', 'signal motor              : std_logic;\n' + sig + '\nbegin\n\n' + asg)
f.r('    reset       => not reset_l_sampled,\n', '    reset       => via_reset,\n', 2)
for n, e in VIA:
    f.r('=> %s,\n' % e, '=> %s,\n' % n)
f.r('=> (joy(3) and keybd_col_in(7)) & keybd_col_in(6 downto 0),\n', '=> via2_pb_in,\n')
f.r('  keyboard : work.fpga64_keyboard\n', '  keyboard : entity work.fpga64_keyboard\n')
f.cut('     pai(7)          => keybd_row_out_s(0),\n', '=> keybd_col_in(2 downto 0),\n',
      '     pai     => kb_pai,\n     pao     => kb_pao,\n     pbi     => kb_pbi,\n     pbo     => kb_pbo,\n')
for n, e, w in RAMEX:
    f.r('  %s : work.ram_conf_8192x8\n' % n, '  %s : entity work.ram_conf_8192x8\n' % n)
    f.r('=> %s,\n' % e, '=> %s_en_l,\n' % n)
    f.r('=> %s,\n' % w, '=> %s_wr_l,\n' % n)
f.r('=> not rom_std,\n', '=> rom_load,\n', 2)
f.save()

print('%s: vic20_vhdl_same, %d copies, %d edits (base %s)' % ('FAILED' if bad else 'PASSED', copies, edits, BASE))
sys.exit(1 if bad else 0)
