#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# zxnext_top's CPU clock: upstream's text and the DE25 copy's, both cut from the sources, side by side in GHDL. After every
# edge of the 56 MHz clock `cpu` must be upstream's CLK_CPU, and an enable must have announced each of its edges; between
# two of those edges CLK_CPU may not move. Speed, pixel lsb and contention change at random. A planted fault must fail.
# usage: tb/de25/zxn_cpuclk.sh   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "zxn_cpuclk.sh: needs ghdl on PATH" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/zxn_cpuclk.XXXXXX"); trap 'rm -rf "$out"' EXIT
python3 -I - "$out" <<'PYEOF'
import re, sys
def cut(path, a, b):                 # from the line that has a (the first after CLOCKS) to the one before b
    t = open(path, encoding='latin1').read().replace('\r', '')
    i = t.index(a, t.index('-- CLOCKS ---')); return t[i:t.index(b, i)]
head = '''library ieee; use ieee.std_logic_1164.all; use ieee.std_logic_unsigned.all;
entity %s is port (CLK_28, CLK_56 : in std_logic; zxn_cpu_speed : in std_logic_vector(1 downto 0);
  zxn_clock_lsb, zxn_clock_contend : in std_logic; clk_o, r_o, f_o : out std_logic); end entity;
architecture rtl of %s is
%s
signal zxn_cpu_speed2 : std_logic_vector(1 downto 0) := "00";
signal clk_28_div : std_logic_vector(17 downto 0) := (others => '0');
begin
clk_28_div <= clk_28_div + 1 when rising_edge(CLK_28);
'''
up = cut('rtl/mister/zxnext_top.vhd', 'process (CLK_28)', '-- Clock Enables')
new = cut('de25/rtl/zxnext_top_a5.vhd', 'process (CLK_i0', '-- Clock Enables')
top = open('de25/rtl/zxnext_top_a5.vhd').read()
sig = '\n'.join(re.search(r'(?m)^\s*signal %s\b.*;$' % n, top).group(0) for n in ('CLK_i0', 'i0_n', 'q0, q1', 'q0_enable, q1_enable', 't28', 'cpu', 'ce_7r'))
open(sys.argv[1] + '/up.vhd', 'w').write(head % ('up', 'up', "signal CLK_i0, q0, q1, q0_enable, q1_enable : std_logic := '0'; signal CLK_CPU : std_logic;") + up + "clk_o <= CLK_CPU; r_o <= '0'; f_o <= '0';\nend architecture;\n")
bad, n = re.subn(r"if q1_n = '1' then", "if false then", new); assert n == 1
for name, body in (('new', new), ('bad', bad)):
    open('%s/%s.vhd' % (sys.argv[1], name), 'w').write(head % ('dut', 'dut', sig) + body + 'clk_o <= cpu; r_o <= ce_cpu_r; f_o <= ce_cpu_f;\nend architecture;\n')
open(sys.argv[1] + '/tb.vhd', 'w').write('''library ieee; use ieee.std_logic_1164.all; use ieee.math_real.all;
entity tb is end entity;
architecture sim of tb is
signal c28, c56, lsb, cont : std_logic := '0'; signal sp : std_logic_vector(1 downto 0) := "00";
signal a, b, r, f : std_logic;
begin
u : entity work.up port map (c28, c56, sp, lsb, cont, a, open, open);
d : entity work.dut port map (c28, c56, sp, lsb, cont, b, r, f);
process
  variable s1, s2 : positive := 7; variable x : real; variable bad, edges : natural := 0; variable la, er, ef : std_logic;
begin
  for i in 0 to 400000 loop
    wait for 7 ns;                       -- just before an edge of CLK_56
    if i > 8 and a /= la then bad := bad + 1; report "upstream's clock moved between two edges of CLK_56"; end if;
    la := a; er := r; ef := f;
    wait for 1 ns; c56 <= '1'; c28 <= not c28;
    wait for 0 ns;
    if c28 = '1' then                    -- its registers change after the edge, as the machine's do
      wait for 1 ps;
      uniform(s1, s2, x); if x < 0.02 then uniform(s1, s2, x); case integer(floor(x * 4.0)) is
        when 0 => sp <= "00"; when 1 => sp <= "01"; when 2 => sp <= "10"; when others => sp <= "11"; end case; end if;
      uniform(s1, s2, x); if x < 0.3 then lsb <= not lsb; end if;
      uniform(s1, s2, x); if x < 0.1 then cont <= not cont; end if;
    end if;
    wait for 1 ns;
    if i > 8 then
      if a /= b then bad := bad + 1; report "the copy's level is not upstream's"; end if;
      if (er = '1') /= (la = '0' and a = '1') or (ef = '1') /= (la = '1' and a = '0') then bad := bad + 1; report "an edge without its enable, or the reverse"; end if;
      if a /= la then edges := edges + 1; end if;
    end if;
    la := a; wait for 7 ns; c56 <= '0'; exit when bad > 5;
  end loop;
  if bad = 0 and edges > 10000 then report "PASS"; else report "FAIL"; end if;
  wait;
end process;
end architecture;
''')
PYEOF
F="--std=93c -fsynopsys -fexplicit -frelaxed"
one() { ( cd "$out" && rm -f work-obj93.cf && ghdl -a $F up.vhd "$1.vhd" tb.vhd && ghdl -e $F tb && ghdl -r $F tb ) > "$out/$1.log" 2>&1 || :; }
one new; one bad
grep -q 'PASS$' "$out/new.log" || { tail -8 "$out/new.log"; echo "FAILED: zxn_cpuclk"; exit 1; }
grep -q 'FAIL$' "$out/bad.log" || { tail -8 "$out/bad.log"; echo "FAILED: zxn_cpuclk, the planted fault was not caught, or did not run"; exit 1; }
echo "PASSED: zxn_cpuclk, the planted fault caught"
