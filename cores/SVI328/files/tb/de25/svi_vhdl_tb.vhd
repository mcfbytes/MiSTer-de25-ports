-- SPDX-License-Identifier: GPL-3.0-or-later
-- svi_hv_tb: vdp18_hor_vert, upstream's (library up) beside the DE25 copy (library a5), every output compared at every
-- clock: PAL and NTSC, a change of standard in mid-frame, and resets of 1, 2 and 1000 clocks at many places.
-- svi_m1_tb: upstream's two ls74 of the M1 wait state beside cv_console_a5.vhd's process, compared where the CPU looks.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;
library a5;

entity svi_hv_tb is
end svi_hv_tb;

architecture tb of svi_hv_tb is
  signal clk                  : std_logic := '0';
  signal en, rst              : boolean := false;
  signal pal                  : std_logic := '0';
  signal done                 : boolean := false;
  signal u_pix, u_line        : up.vdp18_pack.hv_t;
  signal a_pix, a_line        : a5.vdp18_pack.hv_t;
  signal u_inc, u_b, u_hb, u_vb, a_inc, a_b, a_hb, a_vb : boolean;
  signal u_hs, u_vs, a_hs, a_vs : std_logic;
begin
  clk <= not clk after 5 ns when not done else '0';

  u : entity up.vdp18_hor_vert port map (clk_i => clk, clk_en_5m37_i => en, pal_i => pal, reset_i => rst,
    opmode_i => up.vdp18_pack.OPMODE_GRAPH1, num_pix_o => u_pix, num_line_o => u_line, vert_inc_o => u_inc,
    hsync_n_o => u_hs, vsync_n_o => u_vs, blank_o => u_b, hblank_o => u_hb, vblank_o => u_vb);
  a : entity a5.vdp18_hor_vert port map (clk_i => clk, clk_en_5m37_i => en, pal_i => pal, reset_i => rst,
    opmode_i => a5.vdp18_pack.OPMODE_GRAPH1, num_pix_o => a_pix, num_line_o => a_line, vert_inc_o => a_inc,
    hsync_n_o => a_hs, vsync_n_o => a_vs, blank_o => a_b, hblank_o => a_hb, vblank_o => a_vb);

  -- the pixel enable: one clock in eight, as on the board
  enable : process (clk)
    variable n : natural range 0 to 7 := 0;
  begin
    if rising_edge(clk) then
      en <= n = 7;
      n := (n + 1) mod 8;
    end if;
  end process;

  stimulus : process
    variable bad, checks, lines : natural := 0;
    variable last : signed(0 to 8) := (others => '0');
    procedure run(clocks : natural) is
    begin
      for i in 1 to clocks loop
        wait until falling_edge(clk);
        -- the first clock of a reset is not compared: upstream's counter is loaded before it, the copy's on it
        if not (rst and u_line /= a_line) then
          checks := checks + 1;
          if u_pix /= a_pix or u_line /= a_line or u_inc /= a_inc or u_hs /= a_hs or u_vs /= a_vs or
             u_b /= a_b or u_hb /= a_hb or u_vb /= a_vb then
            bad := bad + 1;
          end if;
        end if;
        if a_line /= last then
          lines := lines + 1;
          last := a_line;
        end if;
      end loop;
    end procedure;
    procedure reset(clocks : positive) is
    begin
      wait until rising_edge(clk);
      rst <= true;
      for i in 1 to clocks loop
        wait until rising_edge(clk);
      end loop;
      rst <= false;
      run(1);
      assert a_line = u_line report "the line counters differ after a reset of " & integer'image(clocks) severity error;
    end procedure;
  begin
    for region in std_logic range '0' to '1' loop
      pal <= region;
      reset(1000);
      run(2 * 8 * 342 * 313);
      for i in 1 to 40 loop
        reset(1);
        run(1237 * i);
        reset(2);
        run(911 * i);
      end loop;
    end loop;
    pal <= '0';
    run(3 * 8 * 342 * 313);
    pal <= '1';
    run(3 * 8 * 342 * 313);
    assert bad = 0 report integer'image(bad) & " differences" severity error;
    assert lines > 2000 report "the counters hardly moved" severity error;
    if bad = 0 and lines > 2000 then
      report "PASSED: svi_hv_tb, " & integer'image(checks) & " clocks compared, " & integer'image(lines) & " lines";
    else
      report "FAILED: svi_hv_tb";
    end if;
    done <= true;
    wait;
  end process;
end tb;

library ieee;
use ieee.std_logic_1164.all;
use ieee.math_real.all;
library up;
library a5;

entity svi_m1_tb is
end svi_m1_tb;

architecture tb of svi_m1_tb is
  signal clk          : std_logic := '0';
  signal cen_p, cen_n : std_logic := '0';
  signal m1           : std_logic := '1';
  signal u_wait, u_q, a_wait : std_logic;
  signal done         : boolean := false;
begin
  clk <= not clk after 500 ns when not done else '0';   -- slow: ls74 carries delays of 13 and 25 ns

  u1 : entity up.ls74 port map (d => m1,     clr => '1', pre => u_q, clk => cen_p, q => u_wait);
  u2 : entity up.ls74 port map (d => u_wait, clr => '1', pre => '1', clk => cen_p, q => u_q);
  a  : entity a5.m1_wait_a5 port map (clk_i => clk, clk_en_3m58_p_s => cen_p, m1_n_s => m1, q_o => a_wait);

  stimulus : process (clk)
    variable s1, s2 : positive := 7;
    variable x      : real;
    variable div    : natural range 0 to 11 := 0;
    variable turbo  : boolean := false;
    variable n, bad, low, looks : natural := 0;
  begin
    if rising_edge(clk) then
      n := n + 1;
      -- the CPU reads WAIT_n on the edge with cen_n
      if cen_n = '1' and n > 200 then
        looks := looks + 1;
        if u_wait /= a_wait then bad := bad + 1; end if;
        if a_wait = '0' then low := low + 1; end if;
      end if;
      if cen_p = '1' or cen_n = '1' then                -- M1_n moves only on an enabled edge
        uniform(s1, s2, x);
        if x > 0.5 then m1 <= '1'; else m1 <= '0'; end if;
      end if;
      -- Svi328.sv's enables: 12 clocks a CPU clock, or 3 in tape turbo, chosen at 0
      cen_p <= '0'; cen_n <= '0';
      if div = 0 then
        cen_p <= '1';
        uniform(s1, s2, x);
        turbo := x > 0.5;
        if turbo then div := 2; else div := 11; end if;
      else
        if (turbo and div = 1) or (not turbo and div = 6) then cen_n <= '1'; end if;
        div := div - 1;
      end if;
      if n = 1000000 then
        assert bad = 0 report integer'image(bad) & " differences" severity error;
        if bad = 0 and low > 10000 then
          report "PASSED: svi_m1_tb, " & integer'image(looks) & " looks, " & integer'image(low) & " with the wait active";
        else
          report "FAILED: svi_m1_tb";
        end if;
        done <= true;
      end if;
    end if;
  end process;
end tb;
