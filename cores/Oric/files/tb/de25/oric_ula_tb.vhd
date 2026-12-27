-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/ula.vhd (entity ula_ref) against de25/rtl/ula_a5.vhd in lockstep: every output in every clock, on a screen of random
-- text and attributes read with the core's latency, so that both frame rates and both screen modes come up.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity oric_ula_tb is
	generic (N : integer := 3000000);
end entity;

architecture sim of oric_ula_tb is
	type mem_t is array (0 to 65535) of std_logic_vector(7 downto 0);
	-- 30 % attributes; a mode attribute (18-1F) in 1 of 500 bytes only, so that a mode lasts
	impure function fill return mem_t is
		variable m : mem_t;
		variable r : unsigned(30 downto 0) := to_unsigned(12345, 31);
		variable b : unsigned(7 downto 0);
	begin
		for i in mem_t'range loop
			for k in 0 to 15 loop r := r(29 downto 0) & (r(30) xor r(27)); end loop;
			b := r(7 downto 0);
			if to_integer(r(20 downto 8)) mod 10 < 3 then b(6 downto 5) := "00"; else b(6) := '1'; end if;
			if b(6 downto 3) = "0011" and to_integer(r(29 downto 21)) mod 25 /= 0 then b(3) := '0'; end if;
			m(i) := std_logic_vector(b);
		end loop;
		return m;
	end function;
	signal clk : std_logic := '0';
	signal stop : boolean := false;
	signal rstn, rw, snap_we : std_logic := '0';
	signal snap : std_logic_vector(2 downto 0) := "010";
	signal addr, ad_r : std_logic_vector(15 downto 0) := (others => '0');
	signal db : std_logic_vector(7 downto 0) := (others => '0');
	type out_t is array (0 to 1) of std_logic_vector(23 downto 0);
	type ad_t is array (0 to 1) of std_logic_vector(15 downto 0);
	type md_t is array (0 to 1) of std_logic_vector(2 downto 0);
	signal o : out_t := (others => (others => '0'));
	signal ad : ad_t;
	signal md : md_t;
begin
	clk <= not clk after 5 ns when not stop else '0';

	a : entity work.ula_ref port map (
		RESETn => rstn, CLK_4 => o(0)(0), CLK_4_EN => o(0)(1), CLK => clk, PHI2 => o(0)(2), PHI2_EN => o(0)(3), RW => rw,
		MAPn => '1', DB => db, ADDR => addr, CSRAMn => o(0)(4), SRAM_AD => ad(0), SRAM_OE => o(0)(5), SRAM_CE => o(0)(6),
		SRAM_WE => o(0)(7), LATCH_SRAM => o(0)(8), SNAP_MODE_WE => snap_we, SNAP_MODE => snap, SNAP_MODE_Q => md(0),
		CSIOn => o(0)(9), CSROMn => o(0)(10), R => o(0)(11), G => o(0)(12), B => o(0)(13), SYNC => o(0)(14),
		CLK_PIX => o(0)(15), HBLANK => o(0)(16), VBLANK => o(0)(17), HSYNC => o(0)(18), VSYNC => o(0)(19));
	d : entity work.ula port map (
		RESETn => rstn, CLK_4 => o(1)(0), CLK_4_EN => o(1)(1), CLK => clk, PHI2 => o(1)(2), PHI2_EN => o(1)(3), RW => rw,
		MAPn => '1', DB => db, ADDR => addr, CSRAMn => o(1)(4), SRAM_AD => ad(1), SRAM_OE => o(1)(5), SRAM_CE => o(1)(6),
		SRAM_WE => o(1)(7), LATCH_SRAM => o(1)(8), SNAP_MODE_WE => snap_we, SNAP_MODE => snap, SNAP_MODE_Q => md(1),
		CSIOn => o(1)(9), CSROMn => o(1)(10), R => o(1)(11), G => o(1)(12), B => o(1)(13), SYNC => o(1)(14),
		CLK_PIX => o(1)(15), HBLANK => o(1)(16), VBLANK => o(1)(17), HSYNC => o(1)(18), VSYNC => o(1)(19));

	stim : process
		variable ram : mem_t := fill;
		variable r : unsigned(30 downto 0) := to_unsigned(777, 31);
		variable bad, frames, f60 : integer := 0;
		variable len : integer := 0;
		variable vs : std_logic := '1';
		variable l : line;
	begin
		for i in 1 to N loop
			wait until rising_edge(clk);
			-- the core's block RAM: address registered, then read
			db <= ram(to_integer(unsigned(ad_r)));
			if is_x(ad(0)) then ad_r <= (others => '0'); else ad_r <= ad(0); end if;
			for k in 0 to 4 loop r := r(29 downto 0) & (r(30) xor r(27)); end loop;
			if o(0)(3) = '1' then addr <= std_logic_vector(r(20 downto 5)); rw <= r(4) or r(3); end if;
			snap_we <= '0';
			if i mod 700001 = 700000 then snap_we <= '1'; snap <= std_logic_vector(r(12 downto 10)); end if;
			if i = 20 or i = 1000020 then rstn <= '1'; end if;
			if i = 1000003 then rstn <= '0'; end if;
			wait until falling_edge(clk);
			if i > 10 and (o(0) /= o(1) or ad(0) /= ad(1) or md(0) /= md(1)) then
				bad := bad + 1;
				if bad < 5 then write(l, string'("FAIL clock ") & integer'image(i)); writeline(output, l); end if;
			end if;
			len := len + 1;
			if vs = '1' and o(0)(19) = '0' then
				frames := frames + 1;
				if len < 450000 and frames > 1 then f60 := f60 + 1; end if;
				len := 0;
			end if;
			vs := o(0)(19);
		end loop;
		if bad = 0 and frames > 4 and f60 > 0 and f60 < frames - 1 then write(l, string'("PASS "));
		else write(l, string'("FAIL ") & integer'image(bad) & string'(" differences, ")); end if;
		write(l, integer'image(N) & string'(" clocks, ") & integer'image(frames) & string'(" frames, ") & integer'image(f60) & string'(" at 60 Hz"));
		writeline(output, l);
		stop <= true;
		wait;
	end process;
end architecture;
