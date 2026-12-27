-- SPDX-License-Identifier: GPL-3.0-or-later
--------------------------------------------------------------------------------
-- x68k_ram_a5.vhd -- the X68000 core's RAM entities for the DE25-Nano (de25/NOTES.md, "Block RAM")
--
-- This program is free software; you can redistribute it and/or modify it under
-- the terms of the GNU General Public License as published by the Free Software
-- Foundation; either version 3 of the License, or (at your option) any later
-- version. It is distributed WITHOUT ANY WARRANTY; see <https://www.gnu.org/licenses/>.
--
-- The entities of the core's altsyncram files, with their names, generics, ports and port defaults, on the cores of
-- x68k_ram_a5.sv and ram_a5.sv. de25/files_de25.qip lists this file in place of those files. Two entities are not
-- here: GPALETTE/gpram and SPRITE/sprreg, whose instances grpal_a5.vhd and sprregs_a5.vhd pack.
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

package x68k_ram_a5_pkg is
	component x68k_tdp_half is
		generic(AW : integer; DW : integer);
		port(
			clk_f  : in  std_logic;
			addr_f : in  std_logic_vector(AW-1 downto 0);
			d_f    : in  std_logic_vector(DW-1 downto 0);
			we_f   : in  std_logic;
			q_f    : out std_logic_vector(DW-1 downto 0);
			clk_h  : in  std_logic;
			addr_h : in  std_logic_vector(AW-1 downto 0);
			d_h    : in  std_logic_vector(DW-1 downto 0);
			we_h   : in  std_logic;
			q_h    : out std_logic_vector(DW-1 downto 0)
		);
	end component;
	component x68k_gvram_lane is
		generic(AW : integer);
		port(
			clk_f  : in  std_logic;
			addr_f : in  std_logic_vector(AW-1 downto 0);
			q_f    : out std_logic_vector(7 downto 0);
			clk_h  : in  std_logic;
			addr_h : in  std_logic_vector(AW-1 downto 0);
			d_h    : in  std_logic_vector(7 downto 0);
			we_h   : in  std_logic;
			ne_h   : in  std_logic_vector(1 downto 0);
			q_h    : out std_logic_vector(7 downto 0)
		);
	end component;
	component x68k_sdp_be is
		generic(AW : integer; BYTES : integer);
		port(
			wclk  : in  std_logic;
			we    : in  std_logic_vector(BYTES-1 downto 0);
			waddr : in  std_logic_vector(AW-1 downto 0);
			wdata : in  std_logic_vector(BYTES*8-1 downto 0);
			rclk  : in  std_logic;
			raddr : in  std_logic_vector(AW-1 downto 0);
			q     : out std_logic_vector(BYTES*8-1 downto 0)
		);
	end component;
	component x68k_sdp_old is
		generic(AW : integer; DW : integer);
		port(
			clk   : in  std_logic;
			we    : in  std_logic;
			waddr : in  std_logic_vector(AW-1 downto 0);
			wdata : in  std_logic_vector(DW-1 downto 0);
			raddr : in  std_logic_vector(AW-1 downto 0);
			q     : out std_logic_vector(DW-1 downto 0)
		);
	end component;
	component x68k_sdp_mlab is
		generic(AW : integer; DW : integer);
		port(
			wclk  : in  std_logic;
			we    : in  std_logic;
			waddr : in  std_logic_vector(AW-1 downto 0);
			wdata : in  std_logic_vector(DW-1 downto 0);
			rclk  : in  std_logic;
			raddr : in  std_logic_vector(AW-1 downto 0);
			q     : out std_logic_vector(DW-1 downto 0)
		);
	end component;
	component x68k_sram_lane is
		generic(LANE : integer);
		port(
			clock     : in  std_logic;
			address_a : in  std_logic_vector(12 downto 0);
			data_a    : in  std_logic_vector(7 downto 0);
			wren_a    : in  std_logic;
			q_a       : out std_logic_vector(7 downto 0);
			address_b : in  std_logic_vector(12 downto 0);
			data_b    : in  std_logic_vector(7 downto 0);
			wren_b    : in  std_logic;
			q_b       : out std_logic_vector(7 downto 0)
		);
	end component;
	component a5_tdp is
		generic(ABITS : integer; BYTES : integer; BSIZE : integer);
		port(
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
	component a5_spram_sz is
		generic(addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
		port(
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
		generic(addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer;
		        mem_init_file : string);
		port(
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
end x68k_ram_a5_pkg;


-- clock_a is the 80 MHz clock and clock_b the 40 MHz one, in every use (rtl/memory/cachecont.vhd).

library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity CACHEMEMN is
	generic(awidth : integer := 8; dwidth : integer := 8);
	port(
		address_a : in  std_logic_vector(awidth-1 downto 0);
		address_b : in  std_logic_vector(awidth-1 downto 0);
		clock_a   : in  std_logic := '1';
		clock_b   : in  std_logic;
		data_a    : in  std_logic_vector(dwidth-1 downto 0);
		data_b    : in  std_logic_vector(dwidth-1 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(dwidth-1 downto 0);
		q_b       : out std_logic_vector(dwidth-1 downto 0)
	);
end CACHEMEMN;

architecture a5 of CACHEMEMN is
begin
	ram : x68k_tdp_half generic map(AW => awidth, DW => dwidth) port map(
		clk_f => clock_a, addr_f => address_a, d_f => data_a, we_f => wren_a, q_f => q_a,
		clk_h => clock_b, addr_h => address_b, d_h => data_b, we_h => wren_b, q_h => q_b
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity CACHEMEMWN is
	generic(awidth : integer := 8; ramtype : string := "AUTO");
	port(
		data      : in  std_logic_vector(15 downto 0);
		rdaddress : in  std_logic_vector(awidth-1 downto 0);
		rdclock   : in  std_logic;
		wraddress : in  std_logic_vector(awidth-1 downto 0);
		wrclock   : in  std_logic := '1';
		wren      : in  std_logic := '0';
		q         : out std_logic_vector(15 downto 0)
	);
end CACHEMEMWN;

architecture a5 of CACHEMEMWN is
begin
	g_mlab : if ramtype = "MLAB" generate
		ram : x68k_sdp_mlab generic map(AW => awidth, DW => 16) port map(
			wclk => wrclock, we => wren, waddr => wraddress, wdata => data,
			rclk => rdclock, raddr => rdaddress, q => q
		);
	end generate;
	g_m20k : if ramtype /= "MLAB" generate
		signal gnd16 : std_logic_vector(15 downto 0);
	begin
		gnd16 <= (others => '0');
		ram : a5_dpram_difclk generic map(
			addr_width_a => awidth, data_width_a => 16, addr_width_b => awidth, data_width_b => 16, mem_init_file => " "
		) port map(
			clock0 => wrclock, address_a => wraddress, data_a => data, enable_a => '1', wren_a => wren, q_a => open, cs_a => '1',
			clock1 => rdclock, address_b => rdaddress, data_b => gnd16, enable_b => '1', wren_b => '0', q_b => q, cs_b => '1'
		);
	end generate;
end a5;


-- pcgram: clock_a is the 40 MHz clock, clock_b the 80 MHz one, and port b only reads.

library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity pcgram is
	port(
		address_a : in  std_logic_vector(13 downto 0);
		address_b : in  std_logic_vector(13 downto 0);
		clock_a   : in  std_logic := '1';
		clock_b   : in  std_logic;
		data_a    : in  std_logic_vector(7 downto 0);
		data_b    : in  std_logic_vector(7 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(7 downto 0);
		q_b       : out std_logic_vector(7 downto 0)
	);
end pcgram;

architecture a5 of pcgram is
begin
	ram : x68k_tdp_half generic map(AW => 14, DW => 8) port map(
		clk_f => clock_b, addr_f => address_b, d_f => data_b, we_f => wren_b, q_f => q_b,
		clk_h => clock_a, addr_h => address_a, d_h => data_a, we_h => wren_a, q_h => q_a
	);
end a5;


-- fecbuf: clock_a is the 40 MHz clock, clock_b the 80 MHz one.

library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity fecbuf is
	port(
		address_a : in  std_logic_vector(7 downto 0);
		address_b : in  std_logic_vector(7 downto 0);
		clock_a   : in  std_logic := '1';
		clock_b   : in  std_logic;
		data_a    : in  std_logic_vector(15 downto 0);
		data_b    : in  std_logic_vector(15 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(15 downto 0);
		q_b       : out std_logic_vector(15 downto 0)
	);
end fecbuf;

architecture a5 of fecbuf is
begin
	ram : x68k_tdp_half generic map(AW => 8, DW => 16) port map(
		clk_f => clock_b, addr_f => address_b, d_f => data_b, we_f => wren_b, q_f => q_b,
		clk_h => clock_a, addr_h => address_a, d_h => data_a, we_h => wren_a, q_h => q_a
	);
end a5;


-- txtpramh, txtpraml: a RAM with contents cannot be a true dual port here, so one copy for each reader. Port b only
-- reads (rtl/VIDEO/txtpal.vhd ties wren_b low).

library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity txtpramh is
	port(
		address_a : in  std_logic_vector(7 downto 0);
		address_b : in  std_logic_vector(7 downto 0);
		clock_a   : in  std_logic := '1';
		clock_b   : in  std_logic;
		data_a    : in  std_logic_vector(7 downto 0);
		data_b    : in  std_logic_vector(7 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(7 downto 0);
		q_b       : out std_logic_vector(7 downto 0)
	);
end txtpramh;

architecture a5 of txtpramh is
	signal gnd8 : std_logic_vector(7 downto 0);
begin
	gnd8 <= (others => '0');
	copy_a : a5_dpram_difclk generic map(
		addr_width_a => 8, data_width_a => 8, addr_width_b => 8, data_width_b => 8, mem_init_file => "rtl/cycV/TPalH.mif"
	) port map(
		clock0 => clock_a, address_a => address_a, data_a => data_a, enable_a => '1', wren_a => wren_a, q_a => open, cs_a => '1',
		clock1 => clock_a, address_b => address_a, data_b => gnd8, enable_b => '1', wren_b => '0', q_b => q_a, cs_b => '1'
	);
	copy_b : a5_dpram_difclk generic map(
		addr_width_a => 8, data_width_a => 8, addr_width_b => 8, data_width_b => 8, mem_init_file => "rtl/cycV/TPalH.mif"
	) port map(
		clock0 => clock_a, address_a => address_a, data_a => data_a, enable_a => '1', wren_a => wren_a, q_a => open, cs_a => '1',
		clock1 => clock_b, address_b => address_b, data_b => gnd8, enable_b => '1', wren_b => '0', q_b => q_b, cs_b => '1'
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity txtpraml is
	port(
		address_a : in  std_logic_vector(7 downto 0);
		address_b : in  std_logic_vector(7 downto 0);
		clock_a   : in  std_logic := '1';
		clock_b   : in  std_logic;
		data_a    : in  std_logic_vector(7 downto 0);
		data_b    : in  std_logic_vector(7 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(7 downto 0);
		q_b       : out std_logic_vector(7 downto 0)
	);
end txtpraml;

architecture a5 of txtpraml is
	signal gnd8 : std_logic_vector(7 downto 0);
begin
	gnd8 <= (others => '0');
	copy_a : a5_dpram_difclk generic map(
		addr_width_a => 8, data_width_a => 8, addr_width_b => 8, data_width_b => 8, mem_init_file => "rtl/cycV/TPalL.mif"
	) port map(
		clock0 => clock_a, address_a => address_a, data_a => data_a, enable_a => '1', wren_a => wren_a, q_a => open, cs_a => '1',
		clock1 => clock_a, address_b => address_a, data_b => gnd8, enable_b => '1', wren_b => '0', q_b => q_a, cs_b => '1'
	);
	copy_b : a5_dpram_difclk generic map(
		addr_width_a => 8, data_width_a => 8, addr_width_b => 8, data_width_b => 8, mem_init_file => "rtl/cycV/TPalL.mif"
	) port map(
		clock0 => clock_a, address_a => address_a, data_a => data_a, enable_a => '1', wren_a => wren_a, q_a => open, cs_a => '1',
		clock1 => clock_b, address_b => address_b, data_b => gnd8, enable_b => '1', wren_b => '0', q_b => q_b, cs_b => '1'
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity bgvram is
	port(
		data      : in  std_logic_vector(7 downto 0);
		rdaddress : in  std_logic_vector(12 downto 0);
		rdclock   : in  std_logic;
		wraddress : in  std_logic_vector(12 downto 0);
		wrclock   : in  std_logic := '1';
		wren      : in  std_logic := '0';
		q         : out std_logic_vector(7 downto 0)
	);
end bgvram;

architecture a5 of bgvram is
	signal gnd8 : std_logic_vector(7 downto 0);
begin
	gnd8 <= (others => '0');
	ram : a5_dpram_difclk generic map(
		addr_width_a => 13, data_width_a => 8, addr_width_b => 13, data_width_b => 8, mem_init_file => " "
	) port map(
		clock0 => wrclock, address_a => wraddress, data_a => data, enable_a => '1', wren_a => wren, q_a => open, cs_a => '1',
		clock1 => rdclock, address_b => rdaddress, data_b => gnd8, enable_b => '1', wren_b => '0', q_b => q, cs_b => '1'
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity slinebuf is
	port(
		clock     : in  std_logic := '1';
		data      : in  std_logic_vector(7 downto 0);
		rdaddress : in  std_logic_vector(8 downto 0);
		wraddress : in  std_logic_vector(8 downto 0);
		wren      : in  std_logic := '0';
		q         : out std_logic_vector(7 downto 0)
	);
end slinebuf;

architecture a5 of slinebuf is
begin
	ram : x68k_sdp_old generic map(AW => 9, DW => 8) port map(
		clk => clock, we => wren, waddr => wraddress, wdata => data, raddr => rdaddress, q => q
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity dpssram is
	generic(awidth : integer := 8; dwidth : integer := 8);
	port(
		addr1 : in  std_logic_vector(awidth-1 downto 0);
		wdat1 : in  std_logic_vector(dwidth-1 downto 0);
		wr1   : in  std_logic;
		rdat1 : out std_logic_vector(dwidth-1 downto 0);
		addr2 : in  std_logic_vector(awidth-1 downto 0);
		wdat2 : in  std_logic_vector(dwidth-1 downto 0);
		wr2   : in  std_logic;
		rdat2 : out std_logic_vector(dwidth-1 downto 0);
		clk   : in  std_logic
	);
end dpssram;

architecture a5 of dpssram is
begin
	ram : a5_tdp generic map(ABITS => awidth, BYTES => 1, BSIZE => dwidth) port map(
		clock => clk,
		address_a => addr1, data_a => wdat1, wren_a => wr1, byteena_a => "1", q_a => rdat1,
		address_b => addr2, data_b => wdat2, wren_b => wr2, byteena_b => "1", q_b => rdat2
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity sectram is
	port(
		address_a : in  std_logic_vector(8 downto 0);
		address_b : in  std_logic_vector(8 downto 0);
		clock     : in  std_logic := '1';
		data_a    : in  std_logic_vector(7 downto 0);
		data_b    : in  std_logic_vector(7 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(7 downto 0);
		q_b       : out std_logic_vector(7 downto 0)
	);
end sectram;

architecture a5 of sectram is
begin
	ram : a5_tdp generic map(ABITS => 9, BYTES => 1, BSIZE => 8) port map(
		clock => clock,
		address_a => address_a, data_a => data_a, wren_a => wren_a, byteena_a => "1", q_a => q_a,
		address_b => address_b, data_b => data_b, wren_b => wren_b, byteena_b => "1", q_b => q_b
	);
end a5;


-- sramram: two byte lanes. Port b is 8 bits wide; its address bit 0 is 0 for the low byte of a port a word, as in
-- altsyncram's mixed widths.

library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity sramram is
	port(
		address_a : in  std_logic_vector(12 downto 0);
		address_b : in  std_logic_vector(13 downto 0);
		byteena_a : in  std_logic_vector(1 downto 0) := (others => '1');
		clock     : in  std_logic := '1';
		data_a    : in  std_logic_vector(15 downto 0);
		data_b    : in  std_logic_vector(7 downto 0);
		wren_a    : in  std_logic := '0';
		wren_b    : in  std_logic := '0';
		q_a       : out std_logic_vector(15 downto 0);
		q_b       : out std_logic_vector(7 downto 0)
	);
end sramram;

architecture a5 of sramram is
	signal we_al, we_ah, we_bl, we_bh, sel_b : std_logic;
	signal q_bl, q_bh : std_logic_vector(7 downto 0);
begin
	we_al <= wren_a and byteena_a(0);
	we_ah <= wren_a and byteena_a(1);
	we_bl <= wren_b and not address_b(0);
	we_bh <= wren_b and address_b(0);
	process(clock) begin
		if rising_edge(clock) then
			sel_b <= address_b(0);
		end if;
	end process;
	q_b <= q_bh when sel_b = '1' else q_bl;
	ram_l : x68k_sram_lane generic map(LANE => 0) port map(
		clock => clock,
		address_a => address_a, data_a => data_a(7 downto 0), wren_a => we_al, q_a => q_a(7 downto 0),
		address_b => address_b(13 downto 1), data_b => data_b, wren_b => we_bl, q_b => q_bl
	);
	ram_h : x68k_sram_lane generic map(LANE => 1) port map(
		clock => clock,
		address_a => address_a, data_a => data_a(15 downto 8), wren_a => we_ah, q_a => q_a(15 downto 8),
		address_b => address_b(13 downto 1), data_b => data_b, wren_b => we_bh, q_b => q_bh
	);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity sxsidrv_rom is
	port(
		address : in  std_logic_vector(10 downto 0);
		clock   : in  std_logic := '1';
		q       : out std_logic_vector(17 downto 0)
	);
end sxsidrv_rom;

architecture a5 of sxsidrv_rom is
	signal gnd : std_logic_vector(17 downto 0);
begin
	gnd <= (others => '0');
	rom : a5_spram_sz generic map(
		addr_width => 11, data_width => 18, numwords => 2048, mem_init_file => "rtl/diskemu/sxsidrv.mif", mem_name => "MEM"
	) port map(clock => clock, address => address, data => gnd, enable => '1', wren => '0', q => q, cs => '1');
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity ktble0_m is
	port(
		address : in  std_logic_vector(9 downto 0);
		clock   : in  std_logic := '1';
		q       : out std_logic_vector(6 downto 0)
	);
end ktble0_m;

architecture a5 of ktble0_m is
	signal gnd : std_logic_vector(6 downto 0);
begin
	gnd <= (others => '0');
	rom : a5_spram_sz generic map(
		addr_width => 10, data_width => 7, numwords => 1024, mem_init_file => "rtl/MFP/KBIF/ktble0_m.mif", mem_name => "MEM"
	) port map(clock => clock, address => address, data => gnd, enable => '1', wren => '0', q => q, cs => '1');
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity ktbln_m is
	port(
		address : in  std_logic_vector(9 downto 0);
		clock   : in  std_logic := '1';
		q       : out std_logic_vector(6 downto 0)
	);
end ktbln_m;

architecture a5 of ktbln_m is
	signal gnd : std_logic_vector(6 downto 0);
begin
	gnd <= (others => '0');
	rom : a5_spram_sz generic map(
		addr_width => 10, data_width => 7, numwords => 1024, mem_init_file => "rtl/MFP/KBIF/ktbln_m.mif", mem_name => "MEM"
	) port map(clock => clock, address => address, data => gnd, enable => '1', wren => '0', q => q, cs => '1');
end a5;


-- gvram_bram: byte lanes of 64Kx8 instead of nibble planes of 64Kx4, which cost twice the M20K here. clock_a is the
-- 40 MHz clock, clock_b the 80 MHz one, and port b only reads.

library ieee;
use ieee.std_logic_1164.all;
use work.x68k_ram_a5_pkg.all;

entity gvram_bram is
	port(
		c0_address_a   : in  std_logic_vector(15 downto 0);
		c0_data_a      : in  std_logic_vector(15 downto 0);
		c0_wren_a      : in  std_logic := '0';
		c0_nibbleena_a : in  std_logic_vector(3 downto 0) := "1111";
		c0_q_a         : out std_logic_vector(15 downto 0);
		c0_address_b   : in  std_logic_vector(15 downto 0);
		c0_q_b         : out std_logic_vector(15 downto 0);
		c1_address_a   : in  std_logic_vector(15 downto 0);
		c1_data_a      : in  std_logic_vector(15 downto 0);
		c1_wren_a      : in  std_logic := '0';
		c1_nibbleena_a : in  std_logic_vector(3 downto 0) := "1111";
		c1_q_a         : out std_logic_vector(15 downto 0);
		c1_address_b   : in  std_logic_vector(15 downto 0);
		c1_q_b         : out std_logic_vector(15 downto 0);
		clock_a        : in  std_logic;
		clock_b        : in  std_logic
	);
end gvram_bram;

architecture a5 of gvram_bram is
begin
	lanes : for i in 0 to 1 generate
		bank0 : x68k_gvram_lane generic map(AW => 16) port map(
			clk_f => clock_b, addr_f => c0_address_b, q_f => c0_q_b(i*8+7 downto i*8),
			clk_h => clock_a, addr_h => c0_address_a, d_h => c0_data_a(i*8+7 downto i*8), we_h => c0_wren_a,
			ne_h => c0_nibbleena_a(i*2+1 downto i*2), q_h => c0_q_a(i*8+7 downto i*8)
		);
		bank1 : x68k_gvram_lane generic map(AW => 16) port map(
			clk_f => clock_b, addr_f => c1_address_b, q_f => c1_q_b(i*8+7 downto i*8),
			clk_h => clock_a, addr_h => c1_address_a, d_h => c1_data_a(i*8+7 downto i*8), we_h => c1_wren_a,
			ne_h => c1_nibbleena_a(i*2+1 downto i*2), q_h => c1_q_a(i*8+7 downto i*8)
		);
	end generate;
end a5;
