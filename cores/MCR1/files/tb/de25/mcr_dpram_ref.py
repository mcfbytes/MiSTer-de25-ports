#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The benches' upstream core: IN with `entity work.dpram` made a component (tb/de25/dpram_de10.sv). usage: IN OUT"""
import re
import sys

t = open(sys.argv[1], encoding='latin-1').read()
t, n = re.subn(r'entity work\.dpram\s*\ngeneric map\(', 'dpram_de10\ngeneric map(', t)
if not n:
    sys.exit('FAIL mcr_dpram_ref: no dpram in ' + sys.argv[1])
comp = ''' component dpram_de10 generic(dwidth : integer; awidth : integer);
 port(clk_a : in std_logic; we_a : in std_logic := '0'; addr_a : in std_logic_vector(awidth-1 downto 0);
  d_a : in std_logic_vector(dwidth-1 downto 0) := (others => '0'); q_a : out std_logic_vector(dwidth-1 downto 0);
  clk_b : in std_logic; we_b : in std_logic := '0'; addr_b : in std_logic_vector(awidth-1 downto 0);
  d_b : in std_logic_vector(dwidth-1 downto 0) := (others => '0'); q_b : out std_logic_vector(dwidth-1 downto 0));
 end component;
'''
t = t.replace('dWidth => ', 'dwidth => ').replace('aWidth => ', 'awidth => ')
t, n = re.subn(r'^architecture (\w+) of (\w+) is\s*\n', lambda m: m.group(0) + comp, t, count=1, flags=re.M)
if n != 1:
    sys.exit('FAIL mcr_dpram_ref: no architecture')
# upstream's `clock_40 and (not pause)` can make a short extra pulse when a pause ends. The bench's gate is clean: it closes and opens
# while the clock is low, two rising edges after pause changes, as the DE25 copy's enable does
if 'clock_40 and (not pause)' in t:
    t = t.replace('clock_40 and (not pause)', 'clock_40 and (not snd_hold)')
    t, n = re.subn(r'\nbegin\s*\n\s*clock_vid  <= clock_40;', lambda m: '''
 signal pause_s  : std_logic_vector(1 downto 0) := "00";
 signal snd_hold : std_logic := '0';''' + m.group(0) + '''
process (clock_40) begin
	if rising_edge(clock_40) then pause_s <= pause_s(0) & pause; end if;
end process;
process (clock_40) begin
	if falling_edge(clock_40) then snd_hold <= pause_s(1) and not reset; end if;
end process;''', t, count=1)
    if n != 1:
        sys.exit('FAIL mcr_dpram_ref: no begin')
open(sys.argv[2], 'w', encoding='latin-1').write(t)
