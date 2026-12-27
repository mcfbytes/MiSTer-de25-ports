-- SPDX-License-Identifier: GPL-3.0-or-later
-- The three VHDL copies whose structure changed, each (library a5) beside upstream's text (library up):
-- ti994a_hv_tb:  vdp18_hor_vert, every output at every clock; PAL and NTSC, a change in mid-frame, resets of 1, 2, 1000 clocks.
-- ti994a_cpu_tb: tms9900 on random code and data, with waits, ready, interrupts, hold and resets; every output at every clock.
-- ti994a_speech_tb: tispeechsyn, all three models: the list of sound samples must be the same (their clock may shift).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;
library a5;

entity ti994a_hv_tb is
end ti994a_hv_tb;

architecture tb of ti994a_hv_tb is
  signal clk                  : std_logic := '0';
  signal en, rst, pal         : boolean := false;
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

  enable : process (clk)   -- the pixel enable: one clock in eight, as on the board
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
    -- the line limits are loaded by a clock outside the reset, in both texts: nothing is compared before that
    rst <= true;
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    rst <= false;
    for i in 1 to 8 loop wait until rising_edge(clk); end loop;
    for region in boolean loop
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
    pal <= false;
    run(3 * 8 * 342 * 313);
    pal <= true;
    run(3 * 8 * 342 * 313);
    if bad = 0 and lines > 2000 then
      report "PASSED: ti994a_hv_tb, " & integer'image(checks) & " clocks compared, " & integer'image(lines) & " lines";
    else
      report "FAILED: ti994a_hv_tb, " & integer'image(bad) & " differences, " & integer'image(lines) & " lines" severity error;
    end if;
    done <= true;
    wait;
  end process;
end tb;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
library up;
library a5;

entity ti994a_cpu_tb is
end ti994a_cpu_tb;

architecture tb of ti994a_cpu_tb is
  type mem_t is array (0 to 32767) of std_logic_vector(15 downto 0);
  signal clk, done         : std_logic := '0';
  signal rst               : std_logic := '1';
  signal ready             : std_logic := '1';
  signal irq, cruin, hold, turbo : std_logic := '0';
  signal waits             : std_logic_vector(7 downto 0) := x"02";
  signal di                : std_logic_vector(15 downto 0) := x"0000";
  signal ua, ud, aa, ad    : std_logic_vector(15 downto 0);
  signal u, a              : std_logic_vector(7 downto 0);   -- rd wr iaq as int_ack cruout cruclk holda
begin
  clk <= not clk after 5 ns when done = '0' else '0';

  up_cpu : entity up.tms9900 generic map (cycle_clks_g => 1) port map (clk => clk, reset => rst, addr_out => ua, data_in => di, data_out => ud,
    rd => u(7), wr => u(6), ready => ready, iaq => u(5), as => u(4), alu_debug_arg1 => open, alu_debug_arg2 => open, cpu_debug_out => open,
    mult_debug_out => open, int_req => irq, ic03 => "0001", int_ack => u(3), cruin => cruin, cruout => u(2), cruclk => u(1), hold => hold,
    holda => u(0), waits => waits, scratch_en => '0', stuck => open, turbo => turbo);
  a5_cpu : entity a5.tms9900 generic map (cycle_clks_g => 1) port map (clk => clk, reset => rst, addr_out => aa, data_in => di, data_out => ad,
    rd => a(7), wr => a(6), ready => ready, iaq => a(5), as => a(4), alu_debug_arg1 => open, alu_debug_arg2 => open, cpu_debug_out => open,
    mult_debug_out => open, int_req => irq, ic03 => "0001", int_ack => a(3), cruin => cruin, cruout => a(2), cruclk => a(1), hold => hold,
    holda => a(0), waits => waits, scratch_en => '0', stuck => open, turbo => turbo);

  stimulus : process
    variable mem : mem_t;
    variable s1, s2 : positive := 7;
    variable x : real;
    variable bad, writes, fetches, holds, resets, left, idles : natural := 0;
    variable op, idle, moved : boolean := false;   -- the last read was an instruction word; it was IDLE and nothing followed
    impure function rnd(n : positive) return natural is
    begin
      uniform(s1, s2, x);
      return integer(floor(x * real(n)));
    end function;
  begin
    for i in mem'range loop
      mem(i) := std_logic_vector(to_unsigned(rnd(65536), 16));
    end loop;
    mem(0) := x"8300"; mem(1) := x"0100";
    left := 5;
    for c in 1 to 3000000 loop
      wait until rising_edge(clk);
      -- a reset comes from a register, as in ep994a.vhd; so do hold and the data
      if left > 0 then
        left := left - 1;
        if left = 0 then rst <= '0'; end if;
      elsif rnd(20000) = 0 then
        rst <= '1'; left := 2 + rnd(6); resets := resets + 1;
        turbo <= not turbo;
        waits <= std_logic_vector(to_unsigned(rnd(4) * 10, 8));
      end if;
      moved := rnd(400) = 0;
      if moved then hold <= not hold; end if;
      if rnd(3000) = 0 then irq <= not irq; end if;
      if rnd(50) = 0 then ready <= '0'; else ready <= '1'; end if;
      if rnd(3) = 0 then cruin <= not cruin; end if;
      wait until falling_edge(clk);
      -- upstream takes a reset before the next clock, the copy on it: that first clock is not compared
      if not (rst = '1' and rst'last_event < 10 ns) then
        -- inside a reset holda is hold: upstream's follows it at once, the copy's at the next clock
        -- the copy answers hold in IDLE, upstream does not: only there, and only that way round, may holda differ
        idle := op and di = x"0340" and a(7) = '0' and a(6) = '0';
        if idle and a(0) = '1' and u(0) = '0' then idles := idles + 1; end if;
        if u(7 downto 1) /= a(7 downto 1) or (u(0) /= a(0) and not (idle and a(0) = '1') and not (rst = '1' and moved)) or (u(7) = '1' and ua /= aa) or (u(6) = '1' and (ua /= aa or ud /= ad)) then
          bad := bad + 1;
          if bad <= 6 then
            report "differs at " & time'image(now) & ": outputs " & to_string(u) & " and " & to_string(a) & ", addresses " & to_hstring(ua) & " " &
              to_hstring(aa) & ", read data " & to_hstring(di) & ", hold " & std_logic'image(hold) & ", irq " & std_logic'image(irq) & ", reset " & std_logic'image(rst);
          end if;
        end if;
      end if;
      if a(6) = '1' and not is_x(aa) then mem(to_integer(unsigned(aa(15 downto 1)))) := ad; writes := writes + 1; end if;
      if a(7) = '1' then op := a(5) = '1'; end if;
      if a(7) = '1' and not is_x(aa) then di <= mem(to_integer(unsigned(aa(15 downto 1)))); end if;
      if a(5) = '1' then fetches := fetches + 1; end if;
      if a(0) = '1' then holds := holds + 1; end if;
      -- random code runs into itself: a fresh word now and then keeps it moving
      if rnd(200) = 0 then mem(rnd(32768)) := std_logic_vector(to_unsigned(rnd(65536), 16)); end if;
      if rnd(6000) = 0 then mem(rnd(32768)) := x"0340"; end if;   -- IDLE
    end loop;
    if bad = 0 and writes > 10000 and fetches > 10000 and holds > 1000 and resets > 50 and idles > 100 then
      report "PASSED: ti994a_cpu_tb, " & integer'image(fetches) & " clocks of fetching, " & integer'image(resets) & " resets";
    else
      report "FAILED: ti994a_cpu_tb, " & integer'image(bad) & " differences; writes " & integer'image(writes) & ", fetches " &
        integer'image(fetches) & ", holds " & integer'image(holds) & ", holds in IDLE " & integer'image(idles) & ", resets " & integer'image(resets) severity error;
    end if;
    done <= '1';
    wait;
  end process;
end tb;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;
library a5;

entity ti994a_speech_tb is
end ti994a_speech_tb;

architecture tb of ti994a_speech_tb is
  type list_t is array (0 to 65535) of signed(7 downto 0);
  signal clk            : std_logic := '0';
  signal done           : boolean := false;
  signal rst_n          : std_logic := '0';
  signal model          : std_logic_vector(1 downto 0) := "00";
  signal addr           : std_logic_vector(15 downto 0) := x"0000";
  signal data           : std_logic_vector(7 downto 0) := x"00";
  signal mem_n          : std_logic := '1';
  signal dbin           : std_logic := '0';
  signal u_o, a_o       : signed(7 downto 0);
  signal u_ad, a_ad     : std_logic_vector(14 downto 0);
  signal u_rom, a_rom   : std_logic_vector(7 downto 0) := x"00";
  signal u_d, a_d       : std_logic_vector(7 downto 0);
  shared variable u_l, a_l : list_t;
  shared variable u_n, a_n : natural := 0;
  -- a speech ROM's byte: noise, with a stop frame (energy 15) never forced, so the length is the data's
  function rom(ad : std_logic_vector(14 downto 0)) return std_logic_vector is
    variable v : unsigned(31 downto 0);
  begin
    v := resize(unsigned(ad) * to_unsigned(40503, 16), 32);
    return std_logic_vector(v(15 downto 8) xor v(22 downto 15));
  end function;
begin
  clk <= not clk after 5 ns when not done else '0';
  up_s : entity up.tispeechsyn port map (model => model, reset_n_i => rst_n, clk_i => clk, addr_i => addr, data_i => data, data_o => u_d,
    mem_n_i => mem_n, dbin_i => dbin, ready_o => open, aout_o => u_o, sr_re_o => open, sr_addr_o => u_ad, sr_data_i => u_rom);
  a5_s : entity a5.tispeechsyn port map (model => model, reset_n_i => rst_n, clk_i => clk, addr_i => addr, data_i => data, data_o => a_d,
    mem_n_i => mem_n, dbin_i => dbin, ready_o => open, aout_o => a_o, sr_re_o => open, sr_addr_o => a_ad, sr_data_i => a_rom);

  record_all : process (clk)
  begin
    if rising_edge(clk) then
      if not is_x(u_ad) then u_rom <= rom(u_ad); end if;
      if not is_x(a_ad) then a_rom <= rom(a_ad); end if;
      if not is_x(std_logic_vector(u_o)) and u_n < 65535 and (u_n = 0 or u_l(u_n - 1) /= u_o) then u_l(u_n) := u_o; u_n := u_n + 1; end if;
      if not is_x(std_logic_vector(a_o)) and a_n < 65535 and (a_n = 0 or a_l(a_n - 1) /= a_o) then a_l(a_n) := a_o; a_n := a_n + 1; end if;
    end if;
  end process;

  stimulus : process
    variable bad, sounds, first : natural := 0;
    procedure cmd(d : std_logic_vector(7 downto 0)) is   -- the CPU's write to >9400
    begin
      wait until rising_edge(clk);
      addr <= x"9400"; data <= d; mem_n <= '0'; dbin <= '0';
      for i in 1 to 36 loop wait until rising_edge(clk); end loop;
      mem_n <= '1';
      for i in 1 to 200 loop wait until rising_edge(clk); end loop;
    end procedure;
    variable at : unsigned(19 downto 0);
  begin
    for m in 0 to 2 loop
      model <= std_logic_vector(to_unsigned(m, 2));
      rst_n <= '0';
      for i in 1 to 300 loop wait until rising_edge(clk); end loop;
      rst_n <= '1';
      for i in 1 to 300 loop wait until rising_edge(clk); end loop;
      for phrase in 1 to 2 loop
        at := to_unsigned(1000 * m + 317 * phrase, 20);
        for n in 0 to 4 loop cmd("0100" & std_logic_vector(at(4 * n + 3 downto 4 * n))); end loop;
        cmd(x"50");                                       -- speak
        for i in 1 to 84 * 64 * 200 * 3 loop wait until rising_edge(clk); end loop;   -- three frames
        cmd(x"70");
      end loop;
      -- the FIFO: speak external, 16 bytes, then more as it empties
      rst_n <= '0'; for i in 1 to 300 loop wait until rising_edge(clk); end loop; rst_n <= '1';
      cmd(x"60");
      for n in 0 to 40 loop
        cmd(rom(std_logic_vector(to_unsigned(5000 + n, 15))));
        if n > 12 then for i in 1 to 84 * 64 * 32 loop wait until rising_edge(clk); end loop; end if;
      end loop;
      for i in 1 to 84 * 64 * 200 loop wait until rising_edge(clk); end loop;
    end loop;
    sounds := a_n;
    for i in 0 to minimum(u_n, a_n) - 1 loop
      if u_l(i) /= a_l(i) then
        bad := bad + 1;
        if bad <= 4 then
          report "sample " & integer'image(i) & ": " & to_hstring(u_l(i)) & " and " & to_hstring(a_l(i)) & "; next " & to_hstring(u_l(i + 1)) & " and " & to_hstring(a_l(i + 1));
        end if;
      end if;
    end loop;
    -- the runs may end one sample apart
    if bad = 0 and abs (u_n - a_n) <= 1 and sounds > 1000 then
      report "PASSED: ti994a_speech_tb, " & integer'image(sounds) & " samples";
    else
      report "FAILED: ti994a_speech_tb, " & integer'image(bad) & " differences, " & integer'image(u_n) & " and " & integer'image(a_n) &
        " samples" severity error;
    end if;
    done <= true;
    wait;
  end process;
end tb;
