#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# bram_a5.vhd's dpram2 (banks 5 and 7, palettes, copper lists) in GHDL against the behaviour upstream's altsyncram has: port A reads
# and writes on its clock and gives its own new data back, port B reads on the other clock's edge half a period away. The framework's
# RAMs are models here that answer X where the device promises nothing. A planted fault (no bypass) must fail.
# usage: tb/de25/zxn_ram.sh   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "zxn_ram.sh: needs ghdl on PATH" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/zxn_ram.XXXXXX"); trap 'rm -rf "$out"' EXIT
cp de25/rtl/bram_a5.vhd "$out/new.vhd"
sed "s/data_a_o <= new_d when new_q = '1' else qa;/data_a_o <= qa;/" "$out/new.vhd" > "$out/bad.vhd"
cmp -s "$out/new.vhd" "$out/bad.vhd" && { echo "FAILED: zxn_ram, the fault's edit matched nothing"; exit 1; }
cat > "$out/tb.vhd" <<'EOF'
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity a5_spram_sz is
  generic (addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
  port (clock : in std_logic; address : in std_logic_vector(addr_width-1 downto 0); data : in std_logic_vector(data_width-1 downto 0);
        enable, wren : in std_logic; q : out std_logic_vector(data_width-1 downto 0); cs : in std_logic);
end entity;
architecture m of a5_spram_sz is
  type t is array (0 to numwords-1) of std_logic_vector(data_width-1 downto 0); signal mem : t := (others => (others => '0'));
begin
  process (clock) begin if rising_edge(clock) then
    if wren = '1' then mem(to_integer(unsigned(address))) <= data; q <= (others => 'X');
    else q <= mem(to_integer(unsigned(address))); end if;
  end if; end process;
end architecture;
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity a5_dpram_difclk is
  generic (addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer; mem_init_file : string);
  port (clock0 : in std_logic; address_a : in std_logic_vector(addr_width_a-1 downto 0); data_a : in std_logic_vector(data_width_a-1 downto 0);
        enable_a, wren_a : in std_logic; q_a : out std_logic_vector(data_width_a-1 downto 0); cs_a : in std_logic;
        clock1 : in std_logic; address_b : in std_logic_vector(addr_width_b-1 downto 0); data_b : in std_logic_vector(data_width_b-1 downto 0);
        enable_b, wren_b : in std_logic; q_b : out std_logic_vector(data_width_b-1 downto 0); cs_b : in std_logic);
end entity;
architecture m of a5_dpram_difclk is
  type t is array (0 to 2**addr_width_a-1) of std_logic_vector(data_width_a-1 downto 0); signal mem : t := (others => (others => '0'));
begin
  q_a <= (others => 'X');
  process (clock0) begin if rising_edge(clock0) and wren_a = '1' then mem(to_integer(unsigned(address_a))) <= data_a; end if; end process;
  process (clock1) begin if rising_edge(clock1) then q_b <= mem(to_integer(unsigned(address_b))); end if; end process;
end architecture;
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use ieee.math_real.all;
entity tb is end entity;
architecture sim of tb is
  type t is array (0 to 15) of std_logic_vector(7 downto 0);
  signal ck, ckn, we : std_logic := '0'; signal aa, ab : std_logic_vector(3 downto 0) := "0000"; signal d, qa, qb : std_logic_vector(7 downto 0) := x"00";
begin
  ckn <= not ck;
  dut : entity work.dpram2 generic map (addr_width_g => 4, data_width_g => 8) port map (ck, we, aa, d, qa, ckn, ab, qb);
  process
    variable s1, s2 : positive := 5; variable x : real; variable mem : t := (others => x"00"); variable bad : natural := 0;
  begin
    for i in 1 to 20000 loop
      uniform(s1, s2, x); if x < 0.4 then we <= '1'; else we <= '0'; end if;
      uniform(s1, s2, x); aa <= std_logic_vector(to_unsigned(integer(floor(x * 16.0)), 4));
      uniform(s1, s2, x); ab <= std_logic_vector(to_unsigned(integer(floor(x * 16.0)), 4));
      uniform(s1, s2, x); d <= std_logic_vector(to_unsigned(integer(floor(x * 256.0)), 8));
      wait for 5 ns; ck <= '1'; wait for 1 ns;
      if we = '1' then mem(to_integer(unsigned(aa))) := d; end if;
      if qa /= mem(to_integer(unsigned(aa))) then bad := bad + 1; report "port A"; end if;
      wait for 4 ns; ck <= '0'; wait for 1 ns;
      if qb /= mem(to_integer(unsigned(ab))) then bad := bad + 1; report "port B"; end if;
      exit when bad > 5;
    end loop;
    if bad = 0 then report "PASS"; else report "FAIL"; end if;
    wait;
  end process;
end architecture;
EOF
F="--std=93c -fsynopsys -fexplicit -frelaxed"
one() { ( cd "$out" && rm -f work-obj93.cf && ghdl -a $F "$1.vhd" tb.vhd && ghdl -e $F tb && ghdl -r $F tb ) > "$out/$1.log" 2>&1 || :; }
one new; one bad
grep -q 'PASS$' "$out/new.log" || { tail -8 "$out/new.log"; echo "FAILED: zxn_ram"; exit 1; }
grep -q 'FAIL$' "$out/bad.log" || { tail -8 "$out/bad.log"; echo "FAILED: zxn_ram, the planted fault was not caught, or did not run"; exit 1; }
echo "PASSED: zxn_ram, the planted fault caught"
