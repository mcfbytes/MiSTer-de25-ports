#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of three of the core's VHDL files, as edits: de25/rtl/NAME_a5.vhd must be rtl/NAME.vhd with exactly
# the replacements below (reasons: de25/NOTES.md). VHDL has no preprocessor, so the DE10 build keeps the originals.
# usage: python3 -I tb/de25/trs80_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import hashlib
import os
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

# the save engine waits in state 0b until ddram has taken the word; its address holds meanwhile
BYTE8 = ('						if (ss_ram_addr = x"%s") then\n							ss_state <= x"%s" ; else \n'
         '							ss_state <= x"%s" ; \n						end if ;')
WAIT8 = ('						ss_state <= x"0b" ;\n						if (ss_ram_addr = x"%s") then\n							ss_next <= x"%s" ; else \n'
         '							ss_next <= x"%s" ; \n						end if ;')
STEP = '						ss_ram_addr <= ss_ram_addr + 1 ; \n'
WAITS = '''				-- DE25-Nano: a word is out only when ddram pulses ready. The RAM keeps showing the next byte while the address holds.
				when x"0b" => if (ss_dd_ready = '1') then
							ss_ram_addr <= ss_ram_addr + 1 ;
							ss_state <= ss_next ;
						end if ;
				when x"34" => if (ss_dd_ready = '1') then ss_state <= ss_next ; end if ;
'''


def go(a, b, tail):
    old = '						ss_state <= x"%s" ; \n' % a
    return tail + old, tail + '						ss_state <= x"34" ; ss_next <= x"%s" ;\n' % b


EDITS = {
    'trs80': ('7f464514', [
        ('signal omkr_d : std_logic_vector(7 downto 0) ;\n\nbegin\n',
         'signal omkr_d : std_logic_vector(7 downto 0) ;\n\n'
         '-- DE25-Nano: port map expressions as signals, and the save engine\'s return state\n'
         'signal reset_n, vram_cs_n, fdc_spt9 : std_logic ;\n'
         'signal fdc_clk_div_v : std_logic_vector(7 downto 0) ;\n'
         'signal ss_next : std_logic_vector(7 downto 0) ;\n\nbegin\n\n'
         'reset_n <= not reset ;\nvram_cs_n <= not vramsel ;\nfdc_spt9 <= omikron and not omkr_port(3) ;\n'
         'fdc_clk_div_v <= conv_std_logic_vector(fdc_clk_div, 8) ;\n'),
        # the Verilog port has 8 bits
        ('			clk_div	    	: in integer;\n', '			clk_div	    	: in std_logic_vector(7 downto 0);\n'),
        ('	clk_div => fdc_clk_div,\n', '	clk_div => fdc_clk_div_v,\n'),
        ('	spt9	=> omikron and not omkr_port(3),\n', '	spt9	=> fdc_spt9,\n'),
        ('	floppy_reset => not reset,\n', '	floppy_reset => reset_n,\n'),
        ('	RESET_n => not reset,\n', '	RESET_n => reset_n,\n'),
        ('	reset => not reset,\n	clk42 => clk42m,\n', '	reset => reset_n,\n	clk42 => clk42m,\n'),
        ('	cs => not vramsel,\n', '	cs => vram_cs_n,\n'),
        # a case on std_logic needs `others` (13630)
        ('					when "11" => clk1774_div', '					when others => clk1774_div'),
        ('					when "11" => fdc_clk_div', '					when others => fdc_clk_div'),
        # 8 bits compared with 2: equal lengths read the same under every rule
        ('cpua(7 downto 0)="00")', 'cpua(7 downto 0)=x"00")'),
        ('		ss_state <= x"00" ; -- IDLE\n', '		ss_state <= x"00" ; -- IDLE\n		ss_next <= x"00" ;\n'),
        (STEP + BYTE8 % ('4000', '10', '03'), WAIT8 % ('4000', '10', '03')),
        (STEP + BYTE8 % ('0000', '20', '10'), WAIT8 % ('0000', '20', '10')),
        ('				when x"20"=> if (DDRAM_BUSY=\'0\') then \n', WAITS + '				when x"20"=> if (DDRAM_BUSY=\'0\') then \n'),
        go('31', '31', '-- 3e0X:0010\n'),
        go('32', '32', '						ss_dd_addr(3) <= \'1\' ; -- 3e0X:0018\n'),
        ('  						ss_state <= x"33" ; \n', '						ss_state <= x"34" ; ss_next <= x"33" ;\n'),
        go('02', '02', '						ss_dd_addr(3) <= \'1\' ; -- 3e0X:0028\n'),
    ]),
    'videoctrl': ('321b9650', [
        ('signal rinkp,rpaperp,rborderp : std_logic; \n', 'signal rinkp,rpaperp,rborderp : std_logic; \nsignal vram_wr : std_logic; -- DE25-Nano: port a_wr\'s expression\n'),
        ('vram : dpram\n', 'vram_wr <= not cs and not wr;\n\nvram : dpram\n'),
        ('	a_wr   => not cs and not wr,\n', '	a_wr   => vram_wr,\n'),
    ]),
    'micro_rs232': ('0a480600', [
        ('signal TX_FIFO_WR4 : std_logic_vector(6 downto 0); \n', 'signal TX_FIFO_WR4 : std_logic_vector(6 downto 0); \nsignal RX_FIFO_WR1 : std_logic_vector(4 downto 0); -- DE25-Nano: port a_addr\'s expression\n'),
        ('rs232buf : dpram  -- 32-bytes input buffer\n', 'RX_FIFO_WR1 <= RX_FIFO_WR + 1;\n\nrs232buf : dpram  -- 32-bytes input buffer\n'),
        ('	a_addr => RX_FIFO_WR+1,\n', '	a_addr => RX_FIFO_WR1,\n'),
    ] + [('(speed (31 downto %s)) = x"0000" then' % n, '(speed (31 downto %s)) = 0 then' % n)     # 18 to 24 bits against 16
         for n in (' 8', ' 9', '10', '11', '12', '13', '14')]),
}
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


qip = open('de25/files_de25.qip').read()
for name, (sha, edits) in EDITS.items():
    src, dst = 'rtl/%s.vhd' % name, 'de25/rtl/%s_a5.vhd' % name
    raw = open(src, 'rb').read()
    if hashlib.sha256(raw).hexdigest()[:8] != sha:
        fail('%s is not the text these edits were read against (sha256 %s): read it again' % (src, hashlib.sha256(raw).hexdigest()[:8]))
    t = raw.decode('latin-1').replace('\r\n', '\n')
    for a, b in edits:
        if t.count(a) != 1:
            fail('%s: %d of %r, wanted 1' % (src, t.count(a), a))
        t = t.replace(a, b)
    code = re.sub(r'--[^\n]*', '', t)
    if re.search(r':\s*work\.', code):
        fail('%s: an instance without `entity` is left' % dst)
    for m in re.finditer(r'port\s+map\s*\((.*?)\)\s*;', code, re.S):          # an actual is a name, a slice or a constant
        for x in re.findall(r'=>\s*(.*?)\s*(?:,\s*(?=\w+\s*=>)|$)', m.group(1), re.S):
            if not re.fullmatch(r"\w+(\s*\([\w\s-]+\))?|'[01]'|\(\s*others\s*=>\s*'[01]'\s*\)|'[01]'\s*\)?", x):
                fail('%s: port map expression %r' % (dst, x))
    t = '-- %s for the DE25-Nano: tb/de25/trs80_vhdl.py holds the edits and checks this copy\n' % src + t
    if '--write' in sys.argv:
        open(dst, 'w', newline='', encoding='latin-1').write(t)
    if not os.path.exists(dst) or open(dst, newline='', encoding='latin-1').read() != t:
        fail('%s is not %s with its edits' % (dst, src))
    if '../rtl/%s.vhd ' % name in qip or ' rtl/%s_a5.vhd ' % name not in qip:
        fail('de25/files_de25.qip: %s_a5.vhd belongs there, %s.vhd does not' % (name, name))
print('%s: trs80_vhdl, %d copies, %d edits' % ('FAILED' if fails else 'PASSED', len(EDITS), sum(len(e) for _, e in EDITS.values())))
sys.exit(1 if fails else 0)
