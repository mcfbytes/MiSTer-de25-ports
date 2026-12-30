-- SPDX-License-Identifier: GPL-3.0-or-later
-- de25/rtl/robotron_ram_a5.vhd beside rtl/dpram.vhd's ports (robotron_dpram_ref.vhd), one frequency, side B half a period after side A.
-- ROM form: random writes on the fast clock, random reads on the slow one. CMOS form: both sides write at random, side A
-- no oftener than every GAP fast clocks; at the end of each round both sides read every byte.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity robotron_ram_tb is
	generic ( GAP : integer := 7; ROUNDS : integer := 200 );
end entity;

architecture tb of robotron_ram_tb is
	signal c24, c6 : std_logic := '0';
	signal done : boolean := false;
	signal we, wa_r : std_logic := '0';
	signal wa : std_logic_vector(8 downto 0) := (others => '0');
	signal wd : std_logic_vector(7 downto 0) := (others => '0');
	signal ra : std_logic_vector(8 downto 0) := (others => '0');
	signal q_ref, q_dut : std_logic_vector(7 downto 0);
	signal we_a, we_b : std_logic := '0';
	signal aa, ab : std_logic_vector(7 downto 0) := (others => '0');
	signal da, db : std_logic_vector(3 downto 0) := (others => '0');
	signal qa, qb : std_logic_vector(3 downto 0);
	type mem_t is array(0 to 255) of std_logic_vector(3 downto 0);
	signal model_a : mem_t := (others => "0000");       -- what side A wrote (the upper half)
	signal awr, bad_a, ri : integer := 0;
	signal run_a, reading : boolean := false;
begin
	-- as in the core: side B's clock is side A's inverted. The high phases are short here so that no stimulus, which is
	-- driven on a falling edge, meets a rising edge of the other clock.
	process
	begin
		while not done loop
			c24 <= '1'; wait for 10 ns; c24 <= '0'; wait for 10 ns;
			c6 <= '1'; wait for 10 ns; c6 <= '0'; wait for 10 ns;
		end loop;
		wait;
	end process;

	ref : entity work.dpram generic map (aWidth => 9, dWidth => 8)
		port map (clk_a => c24, we_a => we, addr_a => wa, d_a => wd, q_a => open, clk_b => c6, addr_b => ra, q_b => q_ref);
	rom : entity work.robotron_sdp_a5 generic map (aWidth => 9, dWidth => 8)
		port map (wclk => c24, we => we, waddr => wa, d => wd, rclk => c6, raddr => ra, q => q_dut);
	cmos : entity work.robotron_cmos_a5 generic map (aWidth => 8, dWidth => 4)
		port map (clk_a => c24, we_a => we_a, addr_a => aa, d_a => da, q_a => qa, clk_b => c6, we_b => we_b, addr_b => ab, d_b => db, q_b => qb);

	-- side A: the upper half, no oftener than every GAP fast clocks; while reading it walks the addresses
	process(c24)
		variable s1, s2 : positive := 5;
		variable x : real;
		impure function rnd(n : integer) return integer is
		begin
			uniform(s1, s2, x); return integer(floor(x * real(n)));
		end function;
		variable k, gapn : integer := 0;
		variable d : std_logic_vector(3 downto 0);
		variable wrote : boolean := false;
	begin
		if falling_edge(c24) then
			if wrote then
				if qa /= d then bad_a <= bad_a + 1; end if;          -- write-first, as the DE10's port
			end if;
			wrote := false;
			we_a <= '0';
			if reading then
				aa <= std_logic_vector(to_unsigned(ri, 8));
			elsif gapn > 0 then
				gapn := gapn - 1;
			elsif run_a and rnd(3) > 0 then
				k := 128 + rnd(128); d := std_logic_vector(to_unsigned(rnd(16), 4));
				we_a <= '1'; aa <= std_logic_vector(to_unsigned(k, 8)); da <= d;
				model_a(k) <= d; awr <= awr + 1; wrote := true; gapn := GAP - 1;
			end if;
		end if;
	end process;

	process
		variable s1, s2 : positive := 17;
		variable x : real;
		impure function rnd(n : integer) return integer is
		begin
			uniform(s1, s2, x); return integer(floor(x * real(n)));
		end function;
		variable model : mem_t;
		variable k, bad, reads, bwr, third : integer := 0;
		variable v : std_logic_vector(3 downto 0);
	begin
		-- fill the ROM forms, then compare reads while writing
		for i in 0 to 511 loop
			wait until falling_edge(c24);
			we <= '1'; wa <= std_logic_vector(to_unsigned(i, 9)); wd <= std_logic_vector(to_unsigned(rnd(256), 8));
		end loop;
		wait until falling_edge(c24); we <= '0';
		for i in 0 to 20000 loop
			wait until falling_edge(c6);
			ra <= std_logic_vector(to_unsigned(rnd(512), 9));
			wa <= std_logic_vector(to_unsigned(rnd(512), 9)); wd <= std_logic_vector(to_unsigned(rnd(256), 8));
			if rnd(3) = 0 then we <= '1'; else we <= '0'; end if;
			wait until rising_edge(c6); wait for 1 ns;
			if ra /= wa or we = '0' then      -- a read beside a write of the same byte on another clock is undefined
				reads := reads + 1;
				if q_dut /= q_ref then bad := bad + 1; end if;
			end if;
			wait until falling_edge(c24); we <= '0';
		end loop;
		-- the CMOS form: fill it from side B, then both sides write, side B at most every third slow clock as the CPU
		for i in 0 to 255 loop
			wait until falling_edge(c6);
			we_b <= '1'; ab <= std_logic_vector(to_unsigned(i, 8)); db <= "0000"; model(i) := "0000";
		end loop;
		wait until falling_edge(c6); we_b <= '0';
		for r in 1 to ROUNDS loop
			run_a <= true;
			for t in 0 to 300 loop
				wait until falling_edge(c6);
				third := (third + 1) mod 3;
				if third = 0 and rnd(5) > 0 then
					k := rnd(128); v := std_logic_vector(to_unsigned(rnd(16), 4));
					we_b <= '1'; ab <= std_logic_vector(to_unsigned(k, 8)); db <= v; bwr := bwr + 1; model(k) := v;
					wait until rising_edge(c6); wait for 1 ns;
					if qb /= v then bad := bad + 1; end if;
				else
					we_b <= '0';
				end if;
			end loop;
			wait until falling_edge(c6); we_b <= '0';
			run_a <= false;
			for i in 0 to 7 loop wait until falling_edge(c6); end loop;
			if r mod 5 = 0 then
				reading <= true;
				for i in 0 to 255 loop
					wait until falling_edge(c6); ri <= i; ab <= std_logic_vector(to_unsigned(i, 8));
					wait until rising_edge(c6); wait until rising_edge(c6); wait for 1 ns;      -- side A takes ri a cycle later
					reads := reads + 2;
					if i >= 128 then v := model_a(i); else v := model(i); end if;
					if r = ROUNDS or v /= "UUUU" then
						if qb /= v or qa /= v then bad := bad + 1; end if;
					end if;
				end loop;
				reading <= false;
			end if;
		end loop;
		bad := bad + bad_a;
		if bad = 0 and awr > 1000 and bwr > 1000 then
			report "PASS: robotron_ram_tb, " & integer'image(reads) & " reads, " & integer'image(awr) & " writes of side A, " & integer'image(bwr) & " of side B";
		else
			report "FAIL: robotron_ram_tb, " & integer'image(bad) & " wrong, " & integer'image(awr) & "/" & integer'image(bwr) & " writes";
		end if;
		done <= true;
		wait;
	end process;
end architecture;
