-- SPDX-License-Identifier: GPL-3.0-or-later
-- spram of rtl/spram.vhd for the DE25-Nano (the colour RAM): the same entity on the framework's inferred M20K core
-- (ram_a5.sv, a5_tdp), whose port reads the new data of its own write, as the original does.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity spram is
	generic
	(
		DATA_WIDTH : natural := 8;
		ADDR_WIDTH : natural := 10
	);
	port
	(
		clk  : in  std_logic;
		addr : in  unsigned((ADDR_WIDTH - 1) downto 0);
		data : in  unsigned((DATA_WIDTH - 1) downto 0);
		q    : out unsigned((DATA_WIDTH - 1) downto 0);
		we   : in  std_logic := '0'
	);
end spram;

architecture rtl of spram is
	component a5_tdp is
		generic (ABITS : integer; BYTES : integer; BSIZE : integer);
		port (
			clock     : in  std_logic;
			address_a : in  std_logic_vector(ABITS-1 downto 0);
			data_a    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			wren_a    : in  std_logic;
			byteena_a : in  std_logic_vector(BYTES-1 downto 0);
			q_a       : out std_logic_vector(BYTES*BSIZE-1 downto 0);
			address_b : in  std_logic_vector(ABITS-1 downto 0);
			data_b    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			wren_b    : in  std_logic;
			byteena_b : in  std_logic_vector(BYTES-1 downto 0);
			q_b       : out std_logic_vector(BYTES*BSIZE-1 downto 0)
		);
	end component;
	signal qa    : std_logic_vector((DATA_WIDTH - 1) downto 0);
	signal zeros : std_logic_vector((DATA_WIDTH - 1) downto 0);
begin
	zeros <= (others => '0');
	q     <= unsigned(qa);

	ram : a5_tdp
	generic map (ABITS => ADDR_WIDTH, BYTES => 1, BSIZE => DATA_WIDTH)
	port map (
		clock => clk,
		address_a => std_logic_vector(addr), data_a => std_logic_vector(data), wren_a => we, byteena_a => "1", q_a => qa,
		address_b => std_logic_vector(addr), data_b => zeros, wren_b => '0', byteena_b => "1", q_b => open
	);
end rtl;
