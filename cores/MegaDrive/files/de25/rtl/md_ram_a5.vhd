-- SPDX-License-Identifier: GPL-3.0-or-later
--============================================================================
--  md_ram_a5.vhd -- the entities SVP.vhd and SSP160x.vhd name, on md_ram_a5.sv
--
--  This program is free software; you can redistribute it and/or modify it
--  under the terms of the GNU General Public License as published by the Free
--  Software Foundation; either version 3 of the License, or (at your option)
--  any later version.
--
--  This program is distributed in the hope that it will be useful, but WITHOUT
--  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
--  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
--  more details.
--
--  You should have received a copy of the GNU General Public License along
--  with this program.  If not, see <https://www.gnu.org/licenses/>.
--============================================================================

library ieee;
use ieee.std_logic_1164.all;

entity spram is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock   : in  std_logic;
		address : in  std_logic_vector(addr_width-1 downto 0);
		data    : in  std_logic_vector(data_width-1 downto 0);
		wren    : in  std_logic;
		q       : out std_logic_vector(data_width-1 downto 0)
	);
end entity;

architecture a5 of spram is
	component md_a5_sp
		generic (AW : integer; DW : integer);
		port (
			clk  : in  std_logic;
			addr : in  std_logic_vector(AW-1 downto 0);
			d    : in  std_logic_vector(DW-1 downto 0);
			we   : in  std_logic;
			q    : out std_logic_vector(DW-1 downto 0));
	end component;
begin
	ram : md_a5_sp
		generic map (AW => addr_width, DW => data_width)
		port map (clk => clock, addr => address, d => data, we => wren, q => q);
end architecture;


library ieee;
use ieee.std_logic_1164.all;

entity mlab is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock     : in  std_logic;
		rdaddress : in  std_logic_vector(addr_width-1 downto 0);
		wraddress : in  std_logic_vector(addr_width-1 downto 0);
		data      : in  std_logic_vector(data_width-1 downto 0);
		wren      : in  std_logic;
		q         : out std_logic_vector(data_width-1 downto 0)
	);
end entity;

architecture a5 of mlab is
	component md_a5_mlab
		generic (AW : integer; DW : integer);
		port (
			clk : in  std_logic;
			we  : in  std_logic;
			d   : in  std_logic_vector(DW-1 downto 0);
			wa  : in  std_logic_vector(AW-1 downto 0);
			ra  : in  std_logic_vector(AW-1 downto 0);
			q   : out std_logic_vector(DW-1 downto 0));
	end component;
begin
	ram : md_a5_mlab
		generic map (AW => addr_width, DW => data_width)
		port map (clk => clock, we => wren, d => data, wa => wraddress, ra => rdaddress, q => q);
end architecture;
