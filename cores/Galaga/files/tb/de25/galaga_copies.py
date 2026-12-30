#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes de25/rtl/galaga_a5.vhd from rtl/galaga.vhd; fails when the file differs from what is made.
usage: galaga_copies.py [--write | --control]"""
import re
import sys

SRC, OUT = 'rtl/galaga.vhd', 'de25/rtl/galaga_a5.vhd'
HEAD = '-- Made by tb/de25/galaga_copies.py from rtl/galaga.vhd: do not edit (de25/NOTES.md, "RAMs").\n'
ROMS = {'rom_cpu1': 14, 'rom_cpu2': 12, 'rom_cpu3': 12, 'bg_graphics': 13, 'sp_graphics': 13, 'cs51xx_prog': 10, 'cs54xx_prog': 10}
RAMS = {'bgram': 11, 'wram1': 10}
COMPONENT = '''
 -- the two RAMs written on both edges of clock_18 (de25/rtl/galaga_ram_a5.sv)
 component galaga_ram_a5 is
  generic (AW : integer; DW : integer);
  port (
   clock_a   : in  std_logic;
   wren_a    : in  std_logic;
   address_a : in  std_logic_vector(AW-1 downto 0);
   data_a    : in  std_logic_vector(DW-1 downto 0);
   q_a       : out std_logic_vector(DW-1 downto 0);
   clock_b   : in  std_logic;
   wren_b    : in  std_logic;
   address_b : in  std_logic_vector(AW-1 downto 0);
   data_b    : in  std_logic_vector(DW-1 downto 0);
   q_b       : out std_logic_vector(DW-1 downto 0)
  );
 end component;
'''
# an asynchronous condition that assigns nothing is a clock enable: written as one
NMI_OLD = '''process (clock_18, nmion_n)
begin
 if nmion_n = '1' then
 elsif rising_edge(clock_18) then
	if ena_vidgen = '1' then
		if hcnt = "100000000" then
			if vcnt = "001000000" or vcnt = "011000000" then cpu3_nmi_n <= '0'; end if;
			if vcnt = "001000001" or vcnt = "011000001" then cpu3_nmi_n <= '1'; end if;
		end if;
	end if;
 end if;
end process;
'''
NMI_NEW = '''process (clock_18)
begin
 if rising_edge(clock_18) then
	if nmion_n /= '1' and ena_vidgen = '1' then
		if hcnt = "100000000" then
			if vcnt = "001000000" or vcnt = "011000000" then cpu3_nmi_n <= '0'; end if;
			if vcnt = "001000001" or vcnt = "011000001" then cpu3_nmi_n <= '1'; end if;
		end if;
	end if;
 end if;
end process;
'''


def once(text, old, new):
    if text.count(old) != 1:
        sys.exit('FAIL galaga_copies: %r is there %d times' % (old[:50], text.count(old)))
    return text.replace(old, new)


def make():
    s = open(SRC, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for name, aw in ROMS.items():
        m = re.search(r'^%s : work\.dpram generic map \(%d,8\)\nport map\n\(\n.*?^\);\n' % (name, aw), s, re.M | re.S)
        if not m:
            sys.exit('FAIL galaga_copies: no %s' % name)
        b = m.group(0).replace('work.dpram generic map (%d,8)' % aw, 'entity work.dpram_difclk generic map (%d,8,%d,8)' % (aw, aw))
        b = re.sub(r'\bclock_a\b', 'clock0', b)
        b = re.sub(r'\bclock_b\b', 'clock1', b)
        s = s[:m.start()] + b + s[m.end():]
    for name, aw in RAMS.items():
        s = once(s, '%s : entity work.dpram\ngeneric map(%d,8)\n' % (name, aw), '%s : galaga_ram_a5\ngeneric map(%d,8)\n' % (name, aw))
    s = once(s, '\nbegin\n\nclock_18n <= not clock_18;\n', COMPONENT + 'begin\n\nclock_18n <= not clock_18;\n')
    s = once(s, NMI_OLD, NMI_NEW)
    # 3 bits xor 2 is an error on the DE25: the 2 bits belong to the column, the added bit stays
    for plane in '10':
        s = once(s, "unsigned('%s' & (hcnt(1 downto 0)) xor (flip_hs & flip_hs))" % plane, "unsigned('%s' & (hcnt(1 downto 0) xor (flip_hs & flip_hs)))" % plane)
    if re.search(r'work\.dpram\b', s):
        sys.exit('FAIL galaga_copies: a dpram instance is left')
    return HEAD + s


want = make()
if '--write' in sys.argv:
    open(OUT, 'w', encoding='latin-1', newline='').write(want)
    print('wrote ' + OUT)
    sys.exit(0)
have = open(OUT, encoding='latin-1', newline='').read()
if '--control' in sys.argv:
    have = have.replace("q_b       => cpu1_rom_do", "q_b       => cpu2_rom_do")
    print('ok   control: a hand edit is found' if have != want else 'FAIL control')
    sys.exit(0 if have != want else 1)
print('%s: galaga_copies, %s %s what rtl/galaga.vhd gives' % ('PASSED' if have == want else 'FAILED', OUT, 'is' if have == want else 'is not'))
sys.exit(0 if have == want else 1)
