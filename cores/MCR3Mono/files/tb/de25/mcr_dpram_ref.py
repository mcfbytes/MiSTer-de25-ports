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
t = t.replace('video_Vblank', 'video_vblank')               # the Verilog top's spelling: the netlist is Verilog
# Quartus 17 takes a case without `others`, GHDL does not (mcr3scroll.vhd)
t = re.sub(r'when "11"( => (?:ch|bg)_color <=)', r'when others\1', t)
open(sys.argv[2], 'w', encoding='latin-1').write(t)
