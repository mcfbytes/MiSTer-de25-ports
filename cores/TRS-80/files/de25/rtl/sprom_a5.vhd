-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/sprom.vhd by name, generics and ports for the DE25-Nano: a ROM in M20K (a5_spram_sz of ram_a5.sv, never written).
-- Read data comes one clock after the address, as upstream's UNREGISTERED output; no other outdata_reg_a is provided.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY sprom IS
	GENERIC
	(
		init_file		  : string := "";
		widthad_a		  : natural;
		width_a			  : natural := 8;
		outdata_reg_a : string := "UNREGISTERED"
	);
	PORT
	(
		address		: IN STD_LOGIC_VECTOR (widthad_a-1 DOWNTO 0);
		clock		: IN STD_LOGIC ;
		q		: OUT STD_LOGIC_VECTOR (width_a-1 DOWNTO 0)
	);
END sprom;

ARCHITECTURE SYN OF sprom IS

	COMPONENT a5_spram_sz IS
		generic (addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
		PORT (
			clock   : in  STD_LOGIC;
			address : in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
			data    : in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
			enable  : in  STD_LOGIC;
			wren    : in  STD_LOGIC;
			q       : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
			cs      : in  STD_LOGIC
		);
	END COMPONENT;

	SIGNAL zero : STD_LOGIC_VECTOR (width_a-1 DOWNTO 0);

BEGIN
	assert outdata_reg_a = "UNREGISTERED" report "sprom: a registered output is not provided" severity failure;
	zero <= (others => '0');

	ram : a5_spram_sz
	generic map (addr_width => widthad_a, data_width => width_a, numwords => 2**widthad_a, mem_init_file => init_file, mem_name => "MEM")
	port map (clock => clock, address => address, data => zero, enable => '1', wren => '0', q => q, cs => '1');
END SYN;
