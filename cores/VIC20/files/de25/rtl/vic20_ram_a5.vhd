-- SPDX-License-Identifier: GPL-3.0-or-later
--------------------------------------------------------------------------------
-- vic20_ram_a5.vhd -- rtl/gen_dpram.vhd and rtl/gen_rom.vhd for the DE25-Nano (Agilex 5, Quartus Prime Pro)
--
-- This program is free software; you can redistribute it and/or modify it under
-- the terms of the GNU General Public License as published by the Free Software
-- Foundation; either version 3 of the License, or (at your option) any later
-- version. It is distributed WITHOUT ANY WARRANTY; see <https://www.gnu.org/licenses/>.
--
-- CONTRACT. The same entities, generics, ports and defaults as the originals, listed in de25/files_de25.qip in their
-- place, on the RAMs of de25/rtl/ram_a5.vhd.
--   gen_dpram  clock_a and clock_b must be ONE clock (Agilex 5 has no two-clock true dual-port RAM). A clock enable
--              inside such a RAM is not inferred (Info 276007), so it is outside here: the RAM reads on every clock, and
--              a register holds the word of the last enabled one, as altsyncram's output does. The VIC20's floating-bus
--              emulation reads that held word.
--   gen_rom    port A only writes, port B only reads; the contents are a .mif found from the project root.
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity gen_dpram is
	generic (
		 addr_width_g : integer := 8;
		 data_width_g : integer := 8
	);
	port
	(
		address_a	: in  std_logic_vector (addr_width_g-1 downto 0);
		address_b	: in  std_logic_vector (addr_width_g-1 downto 0);
		clock_a		: in  std_logic  := '1';
		clock_b		: in  std_logic ;
		data_a		: in  std_logic_vector (data_width_g-1 downto 0);
		data_b		: in  std_logic_vector (data_width_g-1 downto 0) := (others => '0');
		enable_a		: in  std_logic  := '1';
		enable_b		: in  std_logic  := '1';
		wren_a		: in  std_logic  := '0';
		wren_b		: in  std_logic  := '0';
		q_a			: out std_logic_vector (data_width_g-1 downto 0);
		q_b			: out std_logic_vector (data_width_g-1 downto 0);
		cs_a        : in  std_logic := '1';
		cs_b        : in  std_logic := '1'
	);
end gen_dpram;

architecture a5 of gen_dpram is

	signal wr_a   : std_logic;
	signal wr_b   : std_logic;
	signal raw_a  : std_logic_vector(data_width_g-1 downto 0);
	signal raw_b  : std_logic_vector(data_width_g-1 downto 0);
	signal hold_a : std_logic_vector(data_width_g-1 downto 0) := (others => '0');
	signal hold_b : std_logic_vector(data_width_g-1 downto 0) := (others => '0');
	signal new_a  : std_logic := '0';  -- the last clock was enabled: raw_a is its word
	signal new_b  : std_logic := '0';
	signal q0     : std_logic_vector(data_width_g-1 downto 0);
	signal q1     : std_logic_vector(data_width_g-1 downto 0);

begin

	wr_a <= wren_a and enable_a;
	wr_b <= wren_b and enable_b;

	ram : entity work.dpram_dif
	generic map (addr_width_g, data_width_g, addr_width_g, data_width_g, " ")
	port map (
		clock     => clock_a,
		address_a => address_a,
		data_a    => data_a,
		wren_a    => wr_a,
		q_a       => raw_a,
		address_b => address_b,
		data_b    => data_b,
		wren_b    => wr_b,
		q_b       => raw_b
	);

	process(clock_a) begin
		if rising_edge(clock_a) then
			new_a <= enable_a;
			new_b <= enable_b;
			if new_a = '1' then
				hold_a <= raw_a;
			end if;
			if new_b = '1' then
				hold_b <= raw_b;
			end if;
		end if;
	end process;

	q0  <= raw_a when new_a = '1' else hold_a;
	q1  <= raw_b when new_b = '1' else hold_b;
	q_a <= q0 when cs_a = '1' else (others => '1');
	q_b <= q1 when cs_b = '1' else (others => '1');

end a5;

--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity gen_rom is
	generic
	(
		INIT_FILE  : string  := " ";
		ADDR_WIDTH : natural := 14;
		START_AI   : std_logic_vector(2 downto 0) := "000"
	);
	port
	(
		wrclock   : in  std_logic;
		wraddress : in  std_logic_vector(15 downto 0) := (others => '0');
		data	    : in  std_logic_vector(7 downto 0) := (others => '0');
		wren      : in  std_logic := '0';

		rdclock   : in  std_logic;
		rdaddress : in  std_logic_vector((ADDR_WIDTH - 1) downto 0);
		q         : out std_logic_vector(7 downto 0);
		cs        : in  std_logic := '1'
	);
end gen_rom;

architecture a5 of gen_rom is

	signal wr : std_logic;

begin

	wr <= wren when wraddress(15 downto 13) = START_AI else '0';

	-- cs low reads all ones, as in the original
	ram : entity work.dpram_difclk
	generic map (ADDR_WIDTH, 8, ADDR_WIDTH, 8, INIT_FILE)
	port map (
		clock0    => wrclock,
		address_a => wraddress(ADDR_WIDTH-1 downto 0),
		data_a    => data,
		wren_a    => wr,
		q_a       => open,
		clock1    => rdclock,
		address_b => rdaddress,
		q_b       => q,
		cs_b      => cs
	);

end a5;
