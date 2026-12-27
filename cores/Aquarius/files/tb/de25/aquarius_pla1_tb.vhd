-- SPDX-License-Identifier: GPL-3.0-or-later
-- de25/rtl/Pla1_a5.vhd (clk, enable) against rtl/Pla1.vhd (library up) on the DE10's gated clock clk and ce, in lockstep:
-- every output at every clock, at the four CPU speeds and the fast tape's, with resets that also fall between two enables.
library ieee;
use ieee.std_logic_1164.all, ieee.numeric_std.all, ieee.math_real.all;
library up;

entity aquarius_pla1_tb is
	generic (PLANT : boolean := false);        -- a planted fault: the enable one clock late
end entity;

architecture tb of aquarius_pla1_tb is
	constant T : time := 17460 ps;
	signal clk, ce, ce_q, ce_dut, gclk, rst : std_logic := '0';
	signal stop : boolean := false;
	signal cpu_in, rom, pack, ram, key, psg : std_logic_vector(7 downto 0) := (others => '0');
	signal addr : std_logic_vector(15 downto 0) := (others => '0');
	signal cfg : std_logic_vector(1 downto 0) := "00";
	signal memwr, iowr, iord, rom_en, cass_in, vsync : std_logic := '0';
	signal a_out, b_out, a_ram, b_ram : std_logic_vector(7 downto 0);
	signal a_c, b_c : std_logic_vector(6 downto 0);
begin
	clk <= not clk after T/2 when not stop;
	gclk <= clk and ce;
	ce_dut <= ce_q when PLANT else ce;

	old : entity up.PLA1 port map (CLK => gclk, RST => rst, CFG => cfg, CPU_IN => cpu_in, CPU_OUT => a_out, ADDR => addr, MEMWR => memwr,
		IOWR => iowr, IORD => iord, VIDEO_WE => a_c(0), DATA_ROM => rom, DATA_ROMPACK => pack, ROM_EN => rom_en, RAM_WE => a_c(1),
		EXT_WE => a_c(2), RAM_IN => ram, RAM_OUT => a_ram, KEY_VALUE => key, PSG_IN => psg, PSG_SEL => a_c(3), LED_OUT => a_c(4),
		CASS_OUT => a_c(5), CASS_IN => cass_in, VSYNC => vsync);
	dut : entity work.Pla1 port map (CLK => clk, CE => ce_dut, RST => rst, CFG => cfg, CPU_IN => cpu_in, CPU_OUT => b_out, ADDR => addr, MEMWR => memwr,
		IOWR => iowr, IORD => iord, VIDEO_WE => b_c(0), DATA_ROM => rom, DATA_ROMPACK => pack, ROM_EN => rom_en, RAM_WE => b_c(1),
		EXT_WE => b_c(2), RAM_IN => ram, RAM_OUT => b_ram, KEY_VALUE => key, PSG_IN => psg, PSG_SEL => b_c(3), LED_OUT => b_c(4),
		CASS_OUT => b_c(5), CASS_IN => cass_in, VSYNC => vsync);
	a_c(6) <= '0'; b_c(6) <= '0';

	process
		variable s1 : positive := 4711;
		variable s2 : positive := 815;
		variable errors, writes : natural := 0;
		variable old_c : std_logic_vector(6 downto 0) := (others => '0');
		variable div : integer;
		impure function rnd(n : positive) return natural is
			variable r : real;
		begin
			uniform(s1, s2, r); return integer(floor(r * real(n)));
		end function;
		impure function vec(w : positive) return std_logic_vector is
		begin
			return std_logic_vector(to_unsigned(rnd(2**w), w));
		end function;
		impure function one(n : positive) return std_logic is    -- '1' once in n
		begin
			if rnd(n) = 0 then return '1'; else return '0'; end if;
		end function;
	begin
		for speed in 0 to 4 loop
			div := 2**(4 - speed);                                 -- 16, 8, 4, 2, and 1 for the fast tape load
			for i in 0 to 40000 loop
				wait until falling_edge(clk);
				-- both are registers' contents since the last rising edge; the outputs have settled
				if i > 40 or speed > 0 then
					if a_out /= b_out or a_ram /= b_ram or a_c /= b_c then
						errors := errors + 1;
						if errors < 5 then report "FAIL speed " & integer'image(speed) & " clock " & integer'image(i) severity warning; end if;
					end if;
				end if;
				if a_c /= old_c then writes := writes + 1; end if;
				old_c := a_c;
				if i mod div = 0 then ce <= '1'; else ce <= '0'; end if;
				wait until rising_edge(clk);
				ce_q <= ce;
				-- after the gated edge too, as the registers behind clk_sys change
				rst     <= one(300) after 1 ns;
				if (i < 40 and speed = 0) then rst <= '1' after 1 ns; end if;
				if rnd(3) = 0 then
					iowr    <= one(2) after 1 ns;
					iord    <= one(3) after 1 ns;
					memwr   <= one(3) after 1 ns;
				end if;
				cpu_in  <= vec(8) after 1 ns;
				addr    <= vec(8) & std_logic_vector(to_unsigned(16#F0# + rnd(16), 8)) after 1 ns;
				rom <= vec(8) after 1 ns; pack <= vec(8) after 1 ns; ram <= vec(8) after 1 ns; key <= vec(8) after 1 ns; psg <= vec(8) after 1 ns;
				cfg <= vec(2) after 1 ns; rom_en <= one(2) after 1 ns; cass_in <= one(2) after 1 ns; vsync <= one(2) after 1 ns;
			end loop;
		end loop;
		if errors = 0 and writes > 1000 then report "DONE five speeds, " & integer'image(writes) & " output changes" severity note;
		else report "FAIL " & integer'image(errors) & " differences, " & integer'image(writes) & " output changes" severity warning; end if;
		stop <= true;
		wait;
	end process;
end architecture;
