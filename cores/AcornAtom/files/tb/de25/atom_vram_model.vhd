-- SPDX-License-Identifier: GPL-3.0-or-later
-- ram_a5.sv's two modules for atom_vram_tb.vhd, as VHDL: 8 bits wide, and X where the device promises nothing.
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;

entity a5_spram_sz is
    generic (addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
    port (clock : in std_logic; address : in std_logic_vector(addr_width-1 downto 0); data : in std_logic_vector(data_width-1 downto 0);
          enable, wren : in std_logic; q : out std_logic_vector(data_width-1 downto 0); cs : in std_logic);
end a5_spram_sz;

architecture model of a5_spram_sz is
    type ram_t is array (0 to numwords-1) of std_logic_vector(data_width-1 downto 0);
    signal ram : ram_t := (others => (others => '0'));
begin
    process (clock)
    begin
        if rising_edge(clock) then
            if wren = '1' then
                ram(conv_integer(address)) <= data;
                q <= (others => 'X');
            else
                q <= ram(conv_integer(address));
            end if;
        end if;
    end process;
end model;

library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;

entity a5_dpram_difclk is
    generic (addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer; mem_init_file : string);
    port (clock0 : in std_logic; address_a : in std_logic_vector(addr_width_a-1 downto 0); data_a : in std_logic_vector(data_width_a-1 downto 0);
          enable_a, wren_a : in std_logic; q_a : out std_logic_vector(data_width_a-1 downto 0); cs_a : in std_logic;
          clock1 : in std_logic; address_b : in std_logic_vector(addr_width_b-1 downto 0); data_b : in std_logic_vector(data_width_b-1 downto 0);
          enable_b, wren_b : in std_logic; q_b : out std_logic_vector(data_width_b-1 downto 0); cs_b : in std_logic);
end a5_dpram_difclk;

architecture model of a5_dpram_difclk is
    type ram_t is array (0 to 2**addr_width_a-1) of std_logic_vector(data_width_a-1 downto 0);
    signal ram : ram_t := (others => (others => '0'));
begin
    q_a <= (others => '0');
    process (clock0)
    begin
        if rising_edge(clock0) then
            if wren_a = '1' then ram(conv_integer(address_a)) <= data_a; end if;
        end if;
    end process;
    process (clock1)
    begin
        if rising_edge(clock1) then q_b <= ram(conv_integer(address_b)); end if;
    end process;
end model;
