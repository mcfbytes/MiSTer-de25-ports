-- SPDX-License-Identifier: GPL-3.0-or-later
-- vdp18_hor_vert, upstream's (library up) beside the DE25 copy (library a5), every output compared at every clock:
-- both regions, a change of region in mid-frame, and resets of 1, 2 and 1000 clocks at many places in the frame.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;
library a5;

entity cv_vdp_tb is
end cv_vdp_tb;

architecture tb of cv_vdp_tb is
  signal clk                  : std_logic := '0';
  signal en, rst              : boolean := false;
  signal pal                  : integer := 0;
  signal done                 : boolean := false;
  signal u_pix, u_line        : up.vdp18_pack.hv_t;
  signal a_pix, a_line        : a5.vdp18_pack.hv_t;
  signal u_inc, u_b, u_hb, u_vb, a_inc, a_b, a_hb, a_vb : boolean;
  signal u_hs, u_vs, a_hs, a_vs : std_logic;
begin
  clk <= not clk after 5 ns when not done else '0';

  u : entity up.vdp18_hor_vert port map (clk_i => clk, clk_en_5m37_i => en, is_pal_g => pal, reset_i => rst,
    opmode_i => up.vdp18_pack.OPMODE_GRAPH1, num_pix_o => u_pix, num_line_o => u_line, vert_inc_o => u_inc,
    hsync_n_o => u_hs, vsync_n_o => u_vs, blank_o => u_b, hblank_o => u_hb, vblank_o => u_vb);
  a : entity a5.vdp18_hor_vert port map (clk_i => clk, clk_en_5m37_i => en, is_pal_g => pal, reset_i => rst,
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
        exit when bad > 100;    -- enough to call it a failure
        wait until falling_edge(clk);
        checks := checks + 1;
        if u_pix /= a_pix or u_line /= a_line or u_inc /= a_inc or u_hs /= a_hs or u_vs /= a_vs or
           u_b /= a_b or u_hb /= a_hb or u_vb /= a_vb then
          bad := bad + 1;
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
      -- compared from the first edge in the reset on: upstream's counter is loaded before it, the copy's by it
      for i in 1 to clocks loop
        wait until rising_edge(clk);
        if i < clocks then
          run(1);
        end if;
      end loop;
      rst <= false;
      run(1);
      assert a_line = u_line report "the line counters differ after a reset of " & integer'image(clocks) severity error;
    end procedure;
  begin
    for region in 0 to 1 loop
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
    pal <= 0;
    run(3 * 8 * 342 * 313);
    pal <= 1;
    run(3 * 8 * 342 * 313);
    assert bad = 0 report integer'image(bad) & " differences" severity error;
    assert lines > 2000 report "the counters hardly moved" severity error;
    if bad = 0 and lines > 2000 then
      report "PASSED: cv_vdp, " & integer'image(checks) & " clocks compared, " & integer'image(lines) & " lines";
    else
      report "FAILED: cv_vdp";
    end if;
    done <= true;
    wait;
  end process;
end tb;
