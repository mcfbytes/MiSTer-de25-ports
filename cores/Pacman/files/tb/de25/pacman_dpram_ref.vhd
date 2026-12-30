-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/dpram.vhd's entity for simulation: its altsyncram is pacman_dpram_model (pacman_models.sv).
library ieee;
use ieee.std_logic_1164.all;

entity dpram is
	generic (addr_width_g : integer := 8; data_width_g : integer := 8);
	port (
		address_a : in std_logic_vector(addr_width_g-1 downto 0);
		address_b : in std_logic_vector(addr_width_g-1 downto 0);
		clock_a   : in std_logic := '1';
		clock_b   : in std_logic;
		data_a    : in std_logic_vector(data_width_g-1 downto 0);
		data_b    : in std_logic_vector(data_width_g-1 downto 0) := (others => '0');
		enable_a  : in std_logic := '1';
		enable_b  : in std_logic := '1';
		wren_a    : in std_logic := '0';
		wren_b    : in std_logic := '0';
		q_a       : out std_logic_vector(data_width_g-1 downto 0);
		q_b       : out std_logic_vector(data_width_g-1 downto 0)
	);
end dpram;

architecture syn of dpram is
	component pacman_dpram_model is
		generic (AW : integer; DW : integer);
		port (
			address_a : in std_logic_vector(addr_width_g-1 downto 0);
			address_b : in std_logic_vector(addr_width_g-1 downto 0);
			clock_a, clock_b, enable_a, enable_b, wren_a, wren_b : in std_logic;
			data_a    : in std_logic_vector(data_width_g-1 downto 0);
			data_b    : in std_logic_vector(data_width_g-1 downto 0);
			q_a       : out std_logic_vector(data_width_g-1 downto 0);
			q_b       : out std_logic_vector(data_width_g-1 downto 0)
		);
	end component;
begin
	ram : pacman_dpram_model
		generic map (addr_width_g, data_width_g)
		port map (address_a => address_a, address_b => address_b, clock_a => clock_a, clock_b => clock_b,
			enable_a => enable_a, enable_b => enable_b, wren_a => wren_a, wren_b => wren_b,
			data_a => data_a, data_b => data_b, q_a => q_a, q_b => q_b);
end syn;
