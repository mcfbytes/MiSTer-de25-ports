-- SPDX-License-Identifier: GPL-3.0-or-later
--------------------------------------------------------------------------------
-- bram_a5.vhd -- the entities of rtl/mister/bram.vhd on the DE25-Nano (Agilex 5)
--
-- This program is free software; you can redistribute it and/or modify it under
-- the terms of the GNU General Public License as published by the Free Software
-- Foundation; either version 3 of the License, or (at your option) any later
-- version. It is distributed WITHOUT ANY WARRANTY; see <https://www.gnu.org/licenses/>.
--
-- Same names, generics and ports, on the framework's ram_a5.sv and zxn_mlab_a5.sv: this chip has neither altsyncram's
-- two-clock RAM with two reading ports nor altdpram. The shapes and what each relies on: de25/NOTES.md, "Block RAM".
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

package zxn_ram_a5_pkg is
	component a5_spram_sz is
		generic (addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
		port (
			clock   : in  std_logic;
			address : in  std_logic_vector(addr_width-1 downto 0);
			data    : in  std_logic_vector(data_width-1 downto 0);
			enable  : in  std_logic;
			wren    : in  std_logic;
			q       : out std_logic_vector(data_width-1 downto 0);
			cs      : in  std_logic
		);
	end component;
	component a5_dpram_difclk is
		generic (addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer; mem_init_file : string);
		port (
			clock0    : in  std_logic;
			address_a : in  std_logic_vector(addr_width_a-1 downto 0);
			data_a    : in  std_logic_vector(data_width_a-1 downto 0);
			enable_a  : in  std_logic;
			wren_a    : in  std_logic;
			q_a       : out std_logic_vector(data_width_a-1 downto 0);
			cs_a      : in  std_logic;
			clock1    : in  std_logic;
			address_b : in  std_logic_vector(addr_width_b-1 downto 0);
			data_b    : in  std_logic_vector(data_width_b-1 downto 0);
			enable_b  : in  std_logic;
			wren_b    : in  std_logic;
			q_b       : out std_logic_vector(data_width_b-1 downto 0);
			cs_b      : in  std_logic
		);
	end component;
	component a5_tdp is
		generic (ABITS : integer; BYTES : integer; BSIZE : integer);
		port (
			clock     : in  std_logic;
			address_a : in  std_logic_vector(ABITS-1 downto 0);
			data_a    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			wren_a    : in  std_logic;
			byteena_a : in  std_logic_vector(BYTES-1 downto 0);
			q_a       : out std_logic_vector(BYTES*BSIZE-1 downto 0);
			address_b : in  std_logic_vector(ABITS-1 downto 0);
			data_b    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			wren_b    : in  std_logic;
			byteena_b : in  std_logic_vector(BYTES-1 downto 0);
			q_b       : out std_logic_vector(BYTES*BSIZE-1 downto 0)
		);
	end component;
	component zxn_mlab_a5 is
		generic (AW : integer; DW : integer);
		port (
			clk : in  std_logic;
			we  : in  std_logic;
			d   : in  std_logic_vector(DW-1 downto 0);
			wa  : in  std_logic_vector(AW-1 downto 0);
			ra  : in  std_logic_vector(AW-1 downto 0);
			q   : out std_logic_vector(DW-1 downto 0)
		);
	end component;
end package;

--------------------------------------------------------------------------------
-- one writing and one reading port, each on its own clock: altera_syncram, DUAL_PORT, M20K
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity zxn_sdp_a5 is
generic (
	aw   : integer := 8;
	dw   : integer := 8;
	init : string  := " "
);
port (
	wclk : in  std_logic;
	we   : in  std_logic;
	wa   : in  std_logic_vector(aw-1 downto 0);
	d    : in  std_logic_vector(dw-1 downto 0);
	rclk : in  std_logic;
	ra   : in  std_logic_vector(aw-1 downto 0);
	q    : out std_logic_vector(dw-1 downto 0)
);
end entity;

architecture rtl of zxn_sdp_a5 is
	constant zero : std_logic_vector(dw-1 downto 0) := (others => '0');
begin

	ram : a5_dpram_difclk
	generic map (addr_width_a => aw, data_width_a => dw, addr_width_b => aw, data_width_b => dw, mem_init_file => init)
	port map (
		clock0 => wclk, address_a => wa, data_a => d,    enable_a => '1', wren_a => we,  q_a => open, cs_a => '1',
		clock1 => rclk, address_b => ra, data_b => zero, enable_b => '1', wren_b => '0', q_b => q,    cs_b => '1'
	);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity keyjoy_sdpram_64_6  is
port
(
	DPRA : in  std_logic_vector(5 downto 0);
	DPO  : out std_logic_vector(5 downto 0);
	CLK  : in  std_logic;
	WE   : in  std_logic;
	A    : in  std_logic_vector(5 downto 0);
	D    : in  std_logic_vector(5 downto 0)
);
end entity;

architecture rtl of keyjoy_sdpram_64_6 is
begin

	-- the read is registered, as upstream's altsyncram has it
	ram : entity work.zxn_sdp_a5
	generic map (aw => 6, dw => 6, init => "rtl/mister/keyjoy_sdpram_64_6.mif")
	port map (wclk => CLK, we => WE, wa => A, d => D, rclk => CLK, ra => DPRA, q => DPO);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity sdpram_128_8 is
port
(
	DPRA : in  std_logic_vector(6 downto 0);
	DPO  : out std_logic_vector(7 downto 0);
	CLK  : in  std_logic;
	WE   : in  std_logic;
	A    : in  std_logic_vector(6 downto 0);
	D    : in  std_logic_vector(7 downto 0)
);
end entity;

architecture rtl of sdpram_128_8 is
begin

	ram : zxn_mlab_a5
	generic map (AW => 7, DW => 8)
	port map (clk => CLK, we => WE, d => D, wa => A, ra => DPRA, q => DPO);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity spram_320_9 is
port
(
	CLK  : in  std_logic;
	WE   : in  std_logic;
	SPO  : out std_logic_vector(8 downto 0);
	A    : in  std_logic_vector(8 downto 0);
	D    : in  std_logic_vector(8 downto 0)
);
end entity;

architecture rtl of spram_320_9 is
begin

	ram : zxn_mlab_a5
	generic map (AW => 9, DW => 9)
	port map (clk => CLK, we => WE, d => D, wa => A, ra => A, q => SPO);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity sdpbram_16k_8 is
port
(
	WEA    : in  std_logic_vector(0 downto 0);   -- as sprites.vhd's component has it
	ADDRA  : in  std_logic_vector(13 downto 0);
	DINA   : in  std_logic_vector(7 downto 0);
	CLKA   : in  std_logic;
	--
	ENB    : in  std_logic;
	ADDRB  : in  std_logic_vector(13 downto 0);
	DOUTB  : out std_logic_vector(7 downto 0);
	CLKB   : in  std_logic
);
end entity;

architecture rtl of sdpbram_16k_8 is
begin

	ram : entity work.zxn_sdp_a5
	generic map (aw => 14, dw => 8)
	port map (wclk => CLKA, we => WEA(0), wa => ADDRA, d => DINA, rclk => CLKB, ra => ADDRB, q => DOUTB);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity sdpram_16_9 is
port
(
	DPRA : in  std_logic_vector(3 downto 0);
	DPO  : out std_logic_vector(8 downto 0);
	CLK  : in  std_logic;
	WE   : in  std_logic;
	A    : in  std_logic_vector(3 downto 0);
	D    : in  std_logic_vector(8 downto 0)
);
end entity;

architecture rtl of sdpram_16_9 is
begin

	ram : zxn_mlab_a5
	generic map (AW => 4, DW => 9)
	port map (clk => CLK, we => WE, d => D, wa => A, ra => DPRA, q => DPO);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity sdpram_64_9 is
port
(
	DPRA  : IN  STD_LOGIC_VECTOR(5 downto 0);
	CLK   : IN STD_LOGIC;
	WE    : IN  STD_LOGIC;
	DPO   : OUT STD_LOGIC_VECTOR(8 downto 0);
	A     : IN  STD_LOGIC_VECTOR(5 downto 0);
	D     : IN  STD_LOGIC_VECTOR(8 downto 0)

);
end entity;

architecture rtl of sdpram_64_9 is
begin

	ram : zxn_mlab_a5
	generic map (AW => 6, DW => 9)
	port map (clk => CLK, we => WE, d => D, wa => A, ra => DPRA, q => DPO);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity tdpram is
generic (
	addr_width_g : integer := 8;
	data_width_g : integer := 8
);
port (
	clk_a_i  : in  std_logic;
	we_a_i   : in  std_logic;
	addr_a_i : in  std_logic_vector(addr_width_g-1 downto 0);
	data_a_i : in  std_logic_vector(data_width_g-1 downto 0);
	data_a_o : out std_logic_vector(data_width_g-1 downto 0);
	--
	clk_b_i  : in  std_logic;
	we_b_i   : in  std_logic;
	addr_b_i : in  std_logic_vector(addr_width_g-1 downto 0);
	data_b_i : in  std_logic_vector(data_width_g-1 downto 0);
	data_b_o : out std_logic_vector(data_width_g-1 downto 0)
);
end entity;

architecture rtl of tdpram is
begin

	-- both ports are on one clock in this core (rtl/serial/uart.vhd), and clk_b_i is not connected
	ram : a5_tdp
	generic map (ABITS => addr_width_g, BYTES => 1, BSIZE => data_width_g)
	port map (
		clock     => clk_a_i,
		address_a => addr_a_i, data_a => data_a_i, wren_a => we_a_i, byteena_a => "1", q_a => data_a_o,
		address_b => addr_b_i, data_b => data_b_i, wren_b => we_b_i, byteena_b => "1", q_b => data_b_o
	);

end architecture;

--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

use work.zxn_ram_a5_pkg.all;

entity dpram2 is
generic (
	addr_width_g : integer := 8;
	data_width_g : integer := 8;
	init_file_g  : string  := " "
);
port (
	clk_a_i  : in  std_logic;
	we_i     : in  std_logic;
	addr_a_i : in  std_logic_vector(addr_width_g-1 downto 0);
	data_a_i : in  std_logic_vector(data_width_g-1 downto 0);
	data_a_o : out std_logic_vector(data_width_g-1 downto 0);
	--
	clk_b_i  : in  std_logic;
	addr_b_i : in  std_logic_vector(addr_width_g-1 downto 0);
	data_b_o : out std_logic_vector(data_width_g-1 downto 0)
);

end entity;

architecture rtl of dpram2 is
	signal qa, new_d : std_logic_vector(data_width_g-1 downto 0);
	signal new_q     : std_logic := '0';
begin

	-- two copies with one writer: the first answers port A on clk_a_i, the second port B on clk_b_i
	copy_a : a5_spram_sz
	generic map (addr_width => addr_width_g, data_width => data_width_g, numwords => 2**addr_width_g, mem_init_file => init_file_g, mem_name => "MEM")
	port map (clock => clk_a_i, address => addr_a_i, data => data_a_i, enable => '1', wren => we_i, q => qa, cs => '1');

	-- a write gives its own data back on port A, as altsyncram's NEW_DATA does
	process (clk_a_i)
	begin
		if rising_edge(clk_a_i) then
			new_q <= we_i;
			new_d <= data_a_i;
		end if;
	end process;
	data_a_o <= new_d when new_q = '1' else qa;

	copy_b : entity work.zxn_sdp_a5
	generic map (aw => addr_width_g, dw => data_width_g, init => init_file_g)
	port map (wclk => clk_a_i, we => we_i, wa => addr_a_i, d => data_a_i, rclk => clk_b_i, ra => addr_b_i, q => data_b_o);

end architecture;
