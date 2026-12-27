-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/mctrl.vhd (library up) beside de25/rtl/mctrl_a5.vhd (library a5), tb/de25/sharpmz_benches.sh: after cold and warm
-- resets of many lengths and a change of model, the DE25's SYSTEM_RESET starts one clock late and ends on the same clock.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library pkgs;
use pkgs.clkgen_pkg.all;
use pkgs.mctrl_pkg.all;
library up;
library a5;

entity sharpmz_rst_tb is
end entity;

architecture tb of sharpmz_rst_tb is
    signal clk, stop        : std_logic := '0';
    signal cold             : std_logic := '1';
    signal warm             : std_logic := '0';
    signal model            : std_logic_vector(7 downto 0) := x"03";
    signal bus_i            : std_logic_vector(CLKBUS_WIDTH);
    signal r_up, r_a5, prev : std_logic;
    signal ends             : integer := 0;
begin
    clk <= not clk after 5 ns when stop = '0' else '0';
    process (clk) begin
        bus_i <= (others => '0');
        bus_i(CKMASTER) <= clk;
    end process;

    U : entity up.mctrl port map (
        CLKBUS => bus_i, COLD_RESET => cold, WARM_RESET => warm, SYSTEM_RESET => r_up, CFG_MODEL => model, CFG_DISPLAY => x"00",
        CFG_DISPLAY2 => x"00", CFG_DISPLAY3 => x"00", CFG_CPU => x"00", CFG_AUDIO => x"00", CFG_CMT => x"00", CFG_USERROM => x"00",
        CFG_FDCROM => x"00", CONFIG => open, CMT_BUS_OUT => (others => '0'), CMT_BUS_IN => (others => '0'), CONFIG_CHAR80 => '0', DEBUG => open);
    A : entity a5.mctrl port map (
        CLKBUS => bus_i, COLD_RESET => cold, WARM_RESET => warm, SYSTEM_RESET => r_a5, CFG_MODEL => model, CFG_DISPLAY => x"00",
        CFG_DISPLAY2 => x"00", CFG_DISPLAY3 => x"00", CFG_CPU => x"00", CFG_AUDIO => x"00", CFG_CMT => x"00", CFG_USERROM => x"00",
        CFG_FDCROM => x"00", CONFIG => open, CMT_BUS_OUT => (others => '0'), CMT_BUS_IN => (others => '0'), CONFIG_CHAR80 => '0', DEBUG => open);

    -- sampled before each rising edge: equal, but for the clock in which upstream's rises
    process (clk) begin
        if falling_edge(clk) then
            prev <= r_up;
            assert r_a5 = r_up or (r_up = '1' and prev = '0' and r_a5 = '0') report "FAIL sharpmz_rst: the resets differ" severity failure;
            if r_up = '0' and prev = '1' then ends <= ends + 1; end if;
        end if;
    end process;

    process
        procedure ticks(n : natural) is
        begin
            for i in 1 to n loop wait until rising_edge(clk); end loop;
        end procedure;
    begin
        ticks(5); cold <= '0'; ticks(100);
        for n in 1 to 40 loop
            warm <= '1'; ticks(n); warm <= '0'; ticks(n * 3 mod 50 + 1);
            if n mod 5 = 0 then model <= std_logic_vector(to_unsigned(n / 5 mod 8, 8)); end if;
            ticks(n * 7 mod 90 + 1);
            if n mod 8 = 0 then cold <= '1'; ticks(n); cold <= '0'; end if;
        end loop;
        ticks(100);
        assert ends > 15 report "FAIL sharpmz_rst: too few resets ended" severity failure;
        report "PASS sharpmz_rst: " & integer'image(ends) & " resets";
        stop <= '1'; wait;
    end process;
end architecture;
