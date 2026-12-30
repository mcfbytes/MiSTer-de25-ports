-- SPDX-License-Identifier: GPL-3.0-or-later
-- The Z80's VHDL text driven by a file of pins, its outputs written after every clock (nmk16_t80.sh).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity tb is end tb;
architecture sim of tb is
	signal clk : std_logic := '0';
	signal p : std_logic_vector(15 downto 0) := (others => '0');
	signal di, do : std_logic_vector(7 downto 0);
	signal a : std_logic_vector(15 downto 0);
	signal q : std_logic_vector(7 downto 0);
	type rom_t is array (0 to 255) of std_logic_vector(7 downto 0);
	signal rom : rom_t := (others => (others => '0'));
	function ch(b : std_logic) return character is
	begin if b = '1' then return '1'; elsif b = '0' then return '0'; else return 'x'; end if; end;
	function sl(c : character) return std_logic is
	begin if c = '1' then return '1'; else return '0'; end if; end;
begin
	process (p, a, rom)
	begin
		di <= p(7 downto 0);
		if p(15) = '1' then
			if is_x(a) then di <= x"00"; else di <= rom(to_integer(unsigned(a(7 downto 0)))); end if;
		end if;
	end process;
	u : entity work.T80s port map (RESET_n => p(14), CLK => clk, CEN => p(13), WAIT_n => p(12), INT_n => p(11), NMI_n => p(10), BUSRQ_n => p(9), OUT0 => p(8),
		DI => di, M1_n => q(7), MREQ_n => q(6), IORQ_n => q(5), RD_n => q(4), WR_n => q(3), RFSH_n => q(2), HALT_n => q(1), BUSAK_n => q(0), A => a, DO => do);
	process
		file fi : text open read_mode is "stim.txt"; file fr : text open read_mode is "stim.txt.rom"; file fo : text open write_mode is "vhdl.txt";
		variable l, w : line; variable s : string(1 to 16); variable b : string(1 to 8);
	begin
		for i in 0 to 255 loop readline(fr, l); read(l, b); for k in 0 to 7 loop rom(i)(7 - k) <= sl(b(k + 1)); end loop; end loop;
		while not endfile(fi) loop
			readline(fi, l); read(l, s);
			for k in 0 to 15 loop p(15 - k) <= sl(s(k + 1)); end loop;
			wait for 5 ns; clk <= '1'; wait for 4 ns;
			for k in 15 downto 0 loop write(w, ch(a(k))); end loop; write(w, ' ');
			for k in 7 downto 0 loop write(w, ch(do(k))); end loop; write(w, ' ');
			for k in 7 downto 0 loop write(w, ch(q(k))); end loop; writeline(fo, w);
			wait for 1 ns; clk <= '0'; wait for 5 ns;
		end loop;
		wait;
	end process;
end sim;
