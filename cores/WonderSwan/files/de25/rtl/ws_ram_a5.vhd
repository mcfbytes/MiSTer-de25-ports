-- SPDX-License-Identifier: GPL-3.0-or-later
-- ws_ram_a5.vhd -- rtl/dpram.vhd's dpram for the DE25-Nano (Agilex 5), on the framework's a5_tdp (ram_a5.sv)
--
-- The same entity name, generics and ports, less clken_a and clken_b, which no instance connects (one that did would
-- stop the build). dpram_dif has no instance and is not here.
-- Both ports run on clock_b: the family has no true dual port on two clocks (de25/NOTES.md, "Block RAM").

library ieee;
use ieee.std_logic_1164.all;

entity dpram is
	generic (
		 addr_width : integer := 8;
		 data_width : integer := 8
	);
	port
	(
		clock_a		: in  std_logic;  -- unused: clock_b, or a clock whose every edge is one of clock_b's
		address_a	: in  std_logic_vector (addr_width-1 downto 0);
		data_a		: in  std_logic_vector (data_width-1 downto 0);
		wren_a		: in  std_logic := '0';
		q_a			: out std_logic_vector (data_width-1 downto 0);

		clock_b		: in  std_logic;
		address_b	: in  std_logic_vector (addr_width-1 downto 0);
		data_b		: in  std_logic_vector (data_width-1 downto 0) := (others => '0');
		wren_b		: in  std_logic := '0';
		q_b			: out std_logic_vector (data_width-1 downto 0)
	);
end dpram;

architecture a5 of dpram is

	component a5_tdp is
		generic (ABITS : integer; BYTES : integer; BSIZE : integer);
		port
		(
			clock     : in  std_logic;
			address_a : in  std_logic_vector (ABITS-1 downto 0);
			data_a    : in  std_logic_vector (BYTES*BSIZE-1 downto 0);
			wren_a    : in  std_logic;
			byteena_a : in  std_logic_vector (BYTES-1 downto 0);
			q_a       : out std_logic_vector (BYTES*BSIZE-1 downto 0);
			address_b : in  std_logic_vector (ABITS-1 downto 0);
			data_b    : in  std_logic_vector (BYTES*BSIZE-1 downto 0);
			wren_b    : in  std_logic;
			byteena_b : in  std_logic_vector (BYTES-1 downto 0);
			q_b       : out std_logic_vector (BYTES*BSIZE-1 downto 0)
		);
	end component;

begin

	ram : a5_tdp
		generic map (ABITS => addr_width, BYTES => 1, BSIZE => data_width)
		port map (clock     => clock_b,
		          address_a => address_a, data_a => data_a, wren_a => wren_a, byteena_a => "1", q_a => q_a,
		          address_b => address_b, data_b => data_b, wren_b => wren_b, byteena_b => "1", q_b => q_b);

end a5;
