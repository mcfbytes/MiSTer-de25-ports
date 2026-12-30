-- SPDX-License-Identifier: GPL-3.0-or-later
-- The DE25's "dpram": the generics, ports and port defaults of rtl/dpram.vhd over dkong_ram_a5.sv. clock_b is the same clock
-- as clock_a, or unused with port B, in every instance of this core (de25/NOTES.md, "RAMs").
LIBRARY ieee;
USE ieee.std_logic_1164.all;

entity dpram is
	generic (
		 addr_width_g : integer := 8;
		 data_width_g : integer := 8
	);
	PORT
	(
		address_a	: IN STD_LOGIC_VECTOR (addr_width_g-1 DOWNTO 0);
		address_b	: IN STD_LOGIC_VECTOR (addr_width_g-1 DOWNTO 0) := (others => '0');
		clock_a		: IN STD_LOGIC  := '1';
		clock_b		: IN STD_LOGIC ;
		data_a		: IN STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0) := (others => '0');
		data_b		: IN STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0) := (others => '0');
		enable_a		: IN STD_LOGIC  := '1';
		enable_b		: IN STD_LOGIC  := '1';
		wren_a		: IN STD_LOGIC  := '0';
		wren_b		: IN STD_LOGIC  := '0';
		q_a			: OUT STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0);
		q_b			: OUT STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0)
	);
END dpram;

ARCHITECTURE SYN OF dpram IS
	COMPONENT dkong_dpram_a5 IS
		generic (AW : natural; DW : natural);
		PORT (
			clock     : IN STD_LOGIC;
			enable_a  : IN STD_LOGIC;
			wren_a    : IN STD_LOGIC;
			address_a : IN STD_LOGIC_VECTOR (AW-1 DOWNTO 0);
			data_a    : IN STD_LOGIC_VECTOR (DW-1 DOWNTO 0);
			q_a       : OUT STD_LOGIC_VECTOR (DW-1 DOWNTO 0);
			enable_b  : IN STD_LOGIC;
			wren_b    : IN STD_LOGIC;
			address_b : IN STD_LOGIC_VECTOR (AW-1 DOWNTO 0);
			data_b    : IN STD_LOGIC_VECTOR (DW-1 DOWNTO 0);
			q_b       : OUT STD_LOGIC_VECTOR (DW-1 DOWNTO 0)
		);
	END COMPONENT;
BEGIN
	ram : dkong_dpram_a5
		generic map (AW => addr_width_g, DW => data_width_g)
		port map (clock => clock_a, enable_a => enable_a, wren_a => wren_a, address_a => address_a, data_a => data_a, q_a => q_a,
		          enable_b => enable_b, wren_b => wren_b, address_b => address_b, data_b => data_b, q_b => q_b);
END SYN;
