-- SPDX-License-Identifier: GPL-3.0-or-later
------------------------------------------------------------------------------
-- scratchpad_a5.vhd -- fpga/src/scratchpad.vhd on Agilex 5: same entity, ports and generics, on ram_a5.vhd's RAM
--
-- This program is free software; you can redistribute it and/or modify it
-- under the terms of the GNU General Public License as published by the Free
-- Software Foundation; either version 3 of the License, or (at your option)
-- any later version.
--
-- This program is distributed in the hope that it will be useful, but WITHOUT
-- ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
-- FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
-- more details.
--
-- You should have received a copy of the GNU General Public License along
-- with this program.  If not, see <https://www.gnu.org/licenses/>.
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

-- The CPU never uses it: ep994a ties scratch_en to 0, so wr stays 0 and synthesis removes the RAM on both boards.
entity scratchpad is
	generic (
		widthad_a     : natural := 7;
		width_a       : natural := 16;
		outdata_reg_a : string := "UNREGISTERED"
	);
	port (
		addr : in  std_logic_vector(widthad_a-1 downto 0);
		clk  : in  std_logic;
		din  : in  std_logic_vector(width_a-1 downto 0);
		wr   : in  std_logic;
		dout : out std_logic_vector(width_a-1 downto 0)
	);
end scratchpad;

architecture rtl of scratchpad is
begin
	ram : entity work.spram_sz
		generic map (addr_width => widthad_a, data_width => width_a, numwords => 2**widthad_a)
		port map (clock => clk, address => addr, data => din, wren => wr, q => dout);
end rtl;
