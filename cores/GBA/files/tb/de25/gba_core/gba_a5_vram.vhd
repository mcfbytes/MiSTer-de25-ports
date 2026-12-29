-- SPDX-License-Identifier: GPL-3.0-or-later
-- de25/rtl/gba_ram_a5.sv's gba_a5_vram in VHDL, for the GHDL benches.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gba_a5_vram is
   generic (AW : integer; DW : integer);
   port
   (
      clk    : in  std_logic;
      addr_a : in  std_logic_vector(AW-1 downto 0);
      d_a    : in  std_logic_vector(DW-1 downto 0);
      we_a   : in  std_logic;
      q_a    : out std_logic_vector(DW-1 downto 0) := (others => '0');
      addr_b : in  std_logic_vector(AW-1 downto 0);
      q_b    : out std_logic_vector(DW-1 downto 0) := (others => '0')
   );
end entity;

architecture sim of gba_a5_vram is
   type mem_t is array (0 to 2**AW-1) of std_logic_vector(DW-1 downto 0);
   signal mem : mem_t := (others => (others => '0'));
begin
   process (clk)
   begin
      if rising_edge(clk) then
         q_b <= mem(to_integer(unsigned(addr_b)));
         if we_a = '1' then
            mem(to_integer(unsigned(addr_a))) <= d_a;
            q_a <= d_a;
         else
            q_a <= mem(to_integer(unsigned(addr_a)));
         end if;
      end if;
   end process;
end architecture;
