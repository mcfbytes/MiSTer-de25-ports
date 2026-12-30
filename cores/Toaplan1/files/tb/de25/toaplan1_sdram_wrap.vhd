-- SPDX-License-Identifier: GPL-3.0-or-later
-- tb/de25/toaplan1_sdram.sh: the controller at 70 MHz with plain ports, for ghdl's Verilog.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity wrap is port (
  reset, sync, clk, we, req : in std_logic;
  addr : in unsigned(22 downto 0);
  data : in std_logic_vector(31 downto 0);
  ack, valid : out std_logic;
  q : out std_logic_vector(31 downto 0);
  sdram_a : out unsigned(12 downto 0);
  sdram_ba : out unsigned(1 downto 0);
  sdram_dq : inout std_logic_vector(15 downto 0);
  sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n, sdram_dqml, sdram_dqmh : out std_logic);
end wrap;

architecture a of wrap is
begin
  u : entity work.sdram generic map (CLK_FREQ => 70.0)
    port map (reset => reset, sync => sync, clk => clk, addr => addr, data => data, we => we, req => req, ack => ack, valid => valid,
      q => q, sdram_a => sdram_a, sdram_ba => sdram_ba, sdram_dq => sdram_dq, sdram_cke => sdram_cke, sdram_cs_n => sdram_cs_n,
      sdram_ras_n => sdram_ras_n, sdram_cas_n => sdram_cas_n, sdram_we_n => sdram_we_n, sdram_dqml => sdram_dqml, sdram_dqmh => sdram_dqmh);
end a;
