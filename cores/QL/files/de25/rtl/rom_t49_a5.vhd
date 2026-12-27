-- SPDX-License-Identifier: GPL-3.0-or-later
--------------------------------------------------------------------------------
-- rom_t49_a5.vhd -- rtl/rom_t49.vhd's entity on the DE25-Nano: the 8049's program (Hermes)
--
-- This program is free software; you can redistribute it and/or modify it under
-- the terms of the GNU General Public License as published by the Free Software
-- Foundation; either version 3 of the License, or (at your option) any later
-- version. It is distributed WITHOUT ANY WARRANTY; see <https://www.gnu.org/licenses/>.
--
-- Upstream's name and ports; the build lists this file in place of rtl/rom_t49.vhd. Read data one clock after the
-- address, as there. de25/tools/ql_mif.py makes the .mif from upstream's .hex. ram_a5.vhd's spram_sz is not used:
-- that file also defines a `dpram`, a name this core has for another module.
--------------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY rom_t49 IS
	PORT (
		address : IN  STD_LOGIC_VECTOR (10 DOWNTO 0);
		clock   : IN  STD_LOGIC := '1';
		q       : OUT STD_LOGIC_VECTOR (7 DOWNTO 0)
	);
END rom_t49;

ARCHITECTURE SYN OF rom_t49 IS
	-- ram_a5.vhd's declaration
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
	SIGNAL zero : STD_LOGIC_VECTOR (7 DOWNTO 0);
BEGIN
	zero <= (others => '0');

	rom : a5_spram_sz
	generic map (addr_width => 11, data_width => 8, numwords => 2048, mem_init_file => "de25/rtl/ipc8049.mif", mem_name => "IPCROM")
	port map (clock => clock, address => address, data => zero, enable => '1', wren => '0', q => q, cs => '1');
END SYN;
