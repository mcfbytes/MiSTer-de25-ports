-- SPDX-License-Identifier: GPL-3.0-or-later
-- spram and dpram with rtl/bram.vhd's names, generics and ports, on ram_a5.sv's M20K.
-- dpram: port A only; the core never connects port B. q_b is 0.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY spram IS
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " ";
		mem_name      : string := "MEM"
	);
	PORT (
		clock   : in  STD_LOGIC;
		address : in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data    : in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		enable  : in  STD_LOGIC := '1';
		wren    : in  STD_LOGIC := '0';
		q       : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs      : in  std_logic := '1'
	);
END ENTITY;

ARCHITECTURE SYN OF spram IS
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
BEGIN
	ram : a5_spram_sz
	generic map (addr_width, data_width, 2**addr_width, mem_init_file, mem_name)
	port map (clock, address, data, enable, wren, q, cs);
END SYN;

LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY dpram IS
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " "
	);
	PORT (
		clock     : in  STD_LOGIC;
		address_a : in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data_a    : in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		enable_a  : in  STD_LOGIC := '1';
		wren_a    : in  STD_LOGIC := '0';
		q_a       : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs_a      : in  std_logic := '1';
		address_b : in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0) := (others => '0');
		data_b    : in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		enable_b  : in  STD_LOGIC := '1';
		wren_b    : in  STD_LOGIC := '0';
		q_b       : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs_b      : in  std_logic := '1'
	);
END ENTITY;

ARCHITECTURE SYN OF dpram IS
BEGIN
	ram : entity work.spram
	generic map (addr_width, data_width, mem_init_file)
	port map (clock, address_a, data_a, enable_a, wren_a, q_a, cs_a);
	q_b <= (others => '0');
END SYN;
