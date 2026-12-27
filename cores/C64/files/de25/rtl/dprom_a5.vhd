-- SPDX-License-Identifier: GPL-3.0-or-later
-- dprom of rtl/dprom.vhd for the DE25-Nano: the same entity on the framework's two-clock M20K core (ram_a5.sv).
-- Pro ignores the attribute that gave the original its contents, and a shared variable needs a protected type.

library ieee;
use ieee.std_logic_1164.all;

entity dprom is
	generic
	(
		INIT_FILE  : string  := " ";
		ADDR_WIDTH : natural := 14;
		DATA_WIDTH : natural := 8
	);
	port
	(
		wrclock   : in  std_logic;
		wraddress : in  std_logic_vector((ADDR_WIDTH - 1) downto 0) := (others => '0');
		data      : in  std_logic_vector((DATA_WIDTH - 1) downto 0) := (others => '0');
		wren      : in  std_logic := '0';

		rdclock   : in  std_logic;
		rdaddress : in  std_logic_vector((ADDR_WIDTH - 1) downto 0);
		q         : out std_logic_vector((DATA_WIDTH - 1) downto 0);
		cs        : in  std_logic := '1'
	);
end dprom;

architecture rtl of dprom is
	component a5_dpram_difclk is
		generic (addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer;
		         mem_init_file : string);
		port (
			clock0    : in  std_logic;
			address_a : in  std_logic_vector(addr_width_a-1 downto 0);
			data_a    : in  std_logic_vector(data_width_a-1 downto 0);
			enable_a  : in  std_logic;
			wren_a    : in  std_logic;
			q_a       : out std_logic_vector(data_width_a-1 downto 0);
			cs_a      : in  std_logic;
			clock1    : in  std_logic;
			address_b : in  std_logic_vector(addr_width_b-1 downto 0);
			data_b    : in  std_logic_vector(data_width_b-1 downto 0);
			enable_b  : in  std_logic;
			wren_b    : in  std_logic;
			q_b       : out std_logic_vector(data_width_b-1 downto 0);
			cs_b      : in  std_logic
		);
	end component;
	signal zeros : std_logic_vector((DATA_WIDTH - 1) downto 0);
begin
	zeros <= (others => '0');

	-- cs low reads ones, and does not hold back a write: as in the original
	ram : a5_dpram_difclk
	generic map (ADDR_WIDTH, DATA_WIDTH, ADDR_WIDTH, DATA_WIDTH, INIT_FILE)
	port map (
		clock0 => wrclock, address_a => wraddress, data_a => data, enable_a => '1', wren_a => wren, q_a => open, cs_a => '1',
		clock1 => rdclock, address_b => rdaddress, data_b => zeros, enable_b => '1', wren_b => '0', q_b => q, cs_b => cs
	);
end rtl;
