-- SPDX-License-Identifier: GPL-3.0-or-later
-- VideoRam_a5 (library a5) against upstream's VideoRam (library up): random traffic on both ports at the core's two clocks.
-- A read on port B within 2 ns of a write to the same word is not compared: no device promises its answer.
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_arith.all;
use ieee.math_real.all;
library up;
library a5;

entity atom_vram_tb is
end atom_vram_tb;

architecture tb of atom_vram_tb is
    signal clka, clkb, wea, done, ready : std_logic := '0';
    signal addra, addrb             : std_logic_vector(12 downto 0) := (others => '0');
    signal dina                     : std_logic_vector(7 downto 0) := (others => '0');
    signal zero                     : std_logic_vector(7 downto 0) := (others => '0');
    signal ua, ub, na, nb           : std_logic_vector(7 downto 0);
    signal t_wr                     : time := 0 ns;
    signal a_wr                     : std_logic_vector(12 downto 0) := (others => '0');
begin
    clka <= not clka after 15.625 ns when done = '0' else '0';
    clkb <= not clkb after 11.640 ns when done = '0' else '0';

    u : entity up.VideoRam port map (clka, wea, addra, dina, ua, clkb, '0', addrb, zero, ub);
    n : entity a5.VideoRam port map (clka, wea, addra, dina, na, clkb, '0', addrb, zero, nb);

    porta : process
        variable s1, s2 : positive := 7;
        variable r      : real;
        variable na_cmp, nwr : integer := 0;
    begin
        -- the 64 words used, written first: upstream's RAM starts as 'U'. So few, that reads meet the words just written
        for i in 0 to 63 loop
            wait until falling_edge(clka);
            wea <= '1'; addra <= conv_std_logic_vector(i * 129, 13); dina <= conv_std_logic_vector(i, 8);
        end loop;
        for i in 1 to 200000 loop
            wait until falling_edge(clka);
            ready <= '1';
            assert na = ua report "FAILED: atom_vram, port A differs" severity failure;
            na_cmp := na_cmp + 1;
            uniform(s1, s2, r); addra <= conv_std_logic_vector(integer(floor(r * 64.0)) * 129, 13);
            uniform(s1, s2, r); dina  <= conv_std_logic_vector(integer(floor(r * 256.0)), 8);
            uniform(s1, s2, r);
            if r < 0.4 then wea <= '1'; nwr := nwr + 1; else wea <= '0'; end if;
        end loop;
        done <= '1';
        assert nwr > 1000 report "FAILED: atom_vram, too few writes" severity failure;
        report "PASSED: atom_vram, " & integer'image(na_cmp) & " reads on port A, " & integer'image(nwr) & " writes";
        wait;
    end process;

    process (clka)
    begin
        if rising_edge(clka) and wea = '1' then t_wr <= now; a_wr <= addra; end if;
    end process;

    portb : process
        variable s1, s2 : positive := 99;
        variable r      : real;
        variable t_rd   : time;
        variable a_rd   : std_logic_vector(12 downto 0);
        variable ok     : std_logic;
        variable nb_cmp : integer := 0;
    begin
        wait until rising_edge(clkb) or done = '1';
        if done = '1' then
            assert nb_cmp > 1000 report "FAILED: atom_vram, too few reads on port B" severity failure;
            report "port B: " & integer'image(nb_cmp) & " reads compared";
            wait;
        end if;
        t_rd := now; a_rd := addrb; ok := ready;
        wait for 3 ns;
        if ok = '1' and not (a_wr = a_rd and t_wr > t_rd - 2 ns) then
            nb_cmp := nb_cmp + 1;
            assert nb = ub report "FAILED: atom_vram, port B differs" severity failure;
        end if;
        uniform(s1, s2, r); addrb <= conv_std_logic_vector(integer(floor(r * 64.0)) * 129, 13);
    end process;
end tb;
