-- SPDX-License-Identifier: GPL-3.0-or-later
-- For tb/de25/c16_vhdl.sh: gen_rom from upstream's text (library up) and the DE25 build's (library a5) on the same loads
-- and reads, compared on every clock. A word written and read on one clock is undefined and is not asked for.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;
library a5;

entity gen_rom_tb is end entity;

architecture bench of gen_rom_tb is
	signal clk, wren, cs : std_logic := '0';
	signal wa, ra : std_logic_vector(7 downto 0) := (others => '0');
	signal d, qu, qn : std_logic_vector(7 downto 0) := (others => '0');
	signal stop : boolean := false;
begin
	clk <= not clk after 10 ns when not stop;

	dut_u : entity up.gen_rom generic map (INIT_FILE => "x.mif", ADDR_WIDTH => 8)
		port map (wrclock => clk, wraddress => wa, data => d, wren => wren, rdclock => clk, rdaddress => ra, q => qu, cs => cs);
	dut_n : entity a5.gen_rom generic map (INIT_FILE => "x.mif", ADDR_WIDTH => 8)
		port map (wrclock => clk, wraddress => wa, data => d, wren => wren, rdclock => clk, rdaddress => ra, q => qn, cs => cs);

	process is
		variable l : unsigned(30 downto 0) := to_unsigned(4711, 31);
		variable bad, ones, n : natural := 0;
		procedure rnd is begin for i in 1 to 28 loop l := l(29 downto 0) & (l(30) xor l(27)); end loop; end procedure;
	begin
		for k in 1 to 40000 loop
			rnd;
			wa <= std_logic_vector(l(7 downto 0)); d <= std_logic_vector(l(15 downto 8)); wren <= l(16) and l(17);
			ra <= std_logic_vector(l(25 downto 18)); cs <= l(26) or l(27);
			if l(7 downto 0) = l(25 downto 18) then ra <= std_logic_vector(l(25 downto 18) xor "00000001"); end if;
			wait until rising_edge(clk);
			wait until falling_edge(clk);
			n := n + 1;
			if qu /= qn or is_x(qu) then bad := bad + 1; end if;
			if qu = x"ff" then ones := ones + 1; end if;
		end loop;
		assert bad = 0 and ones > 5000 and ones < 20000
			report "FAIL gen_rom: " & integer'image(bad) & " differences, " & integer'image(ones) & " reads of all ones" severity failure;
		report "PASS gen_rom: " & integer'image(n) & " clocks in lockstep";
		stop <= true;
		wait;
	end process;
end architecture;
