-- SPDX-License-Identifier: GPL-3.0-or-later
-- tb/de25/sgb_ram.sh: 128 words of 16 bits written as a download into sgb_a5_boot, one per 3 clocks (the core's: 6 at least), read back as bytes.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity sgb_boot_tb is end entity;
architecture t of sgb_boot_tb is
	signal clk, we : std_logic := '0';
	signal aa, qa  : std_logic_vector(7 downto 0) := (others => '0');
	signal ab : std_logic_vector(6 downto 0) := (others => '0');
	signal db : std_logic_vector(15 downto 0) := (others => '0');
	function b(i : integer) return std_logic_vector is begin return std_logic_vector(to_unsigned((i * 91 + i / 7 + 5) mod 256, 8)); end function;
begin
	dut : entity work.dpram_dif generic map (8, 8, 7, 16, "bootroms/sgb_boot.mif")
		port map (clock => clk, address_a => aa, q_a => qa, address_b => ab, data_b => db, wren_b => we);
	process
		variable bad : integer := 0;
		procedure tick is begin wait for 5 ns; clk <= '1'; wait for 5 ns; clk <= '0'; wait for 0 ns; end procedure;
	begin
		for i in 0 to 127 loop
			ab <= std_logic_vector(to_unsigned(i, 7)); db <= b(2*i+1) & b(2*i); we <= '1'; tick; we <= '0'; tick; tick;
		end loop;
		for i in 0 to 255 loop
			aa <= std_logic_vector(to_unsigned(i, 8)); tick; tick;
			if qa /= b(i) then bad := bad + 1; end if;
		end loop;
		report "boot ROM after a download: " & integer'image(bad) & " wrong of 256";
		assert bad = 0 report "FAIL" severity failure;
		report "PASS";
		wait;
	end process;
end architecture;
