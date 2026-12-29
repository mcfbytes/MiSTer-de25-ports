-- SPDX-License-Identifier: GPL-3.0-or-later
-- The Atari Lynx core's dpram on Agilex 5, in place of rtl/dpram.vhd: same name, generics, ports and defaults.
-- Both instances clock both ports with one clock, so clock_b is not used (de25/NOTES.md, "Block RAM").

library ieee;
use ieee.std_logic_1164.all;

entity dpram is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock_a   : in  std_logic;
		clken_a   : in  std_logic := '1';
		address_a : in  std_logic_vector(addr_width-1 downto 0);
		data_a    : in  std_logic_vector(data_width-1 downto 0);
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width-1 downto 0);

		clock_b   : in  std_logic;
		clken_b   : in  std_logic := '1';
		address_b : in  std_logic_vector(addr_width-1 downto 0);
		data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width-1 downto 0)
	);
end entity;

architecture a5 of dpram is
	component lynx_a5_tdp
		generic (AW : integer; DW : integer);
		port (
			clk    : in  std_logic;
			en_a   : in  std_logic;
			addr_a : in  std_logic_vector(AW-1 downto 0);
			d_a    : in  std_logic_vector(DW-1 downto 0);
			we_a   : in  std_logic;
			q_a    : out std_logic_vector(DW-1 downto 0);
			en_b   : in  std_logic;
			addr_b : in  std_logic_vector(AW-1 downto 0);
			d_b    : in  std_logic_vector(DW-1 downto 0);
			we_b   : in  std_logic;
			q_b    : out std_logic_vector(DW-1 downto 0)
		);
	end component;
begin
	ram : lynx_a5_tdp
		generic map (AW => addr_width, DW => data_width)
		port map (
			clk    => clock_a,
			en_a   => clken_a,
			addr_a => address_a,
			d_a    => data_a,
			we_a   => wren_a,
			q_a    => q_a,
			en_b   => clken_b,
			addr_b => address_b,
			d_b    => data_b,
			we_b   => wren_b,
			q_b    => q_b
		);
end architecture;
