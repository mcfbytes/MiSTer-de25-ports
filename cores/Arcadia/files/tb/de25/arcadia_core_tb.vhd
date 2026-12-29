-- SPDX-License-Identifier: GPL-3.0-or-later
-- Upstream's arcadia_core (library up) and the DE25-Nano's copy (library a5) side by side: the same cartridges,
-- pads, sticks, resets and pauses, every output compared on every clock. tb/de25/arcadia_core.sh prepares both.
-- Every third cartridge is random bytes; the others are random programs that keep writing the video chip's RAM and
-- registers and put what they read (keypads, sticks, collisions, RAM, ROM) on the screen.
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
USE ieee.math_real.ALL;

LIBRARY up;
LIBRARY a5;

ENTITY arcadia_core_tb IS
  GENERIC (GAMES : natural := 12; CLOCKS : natural := 600000);
END ENTITY;

ARCHITECTURE tb OF arcadia_core_tb IS
  SIGNAL clk : std_logic := '0';
  SIGNAL stop : boolean := false;
  SIGNAL osd, pause, reset, swapxy, swapc, dpad_en, dl, wr : std_logic := '0';
  SIGNAL joy0, joy1 : std_logic_vector(31 DOWNTO 0) := (OTHERS => '0');
  SIGNAL ana0, ana1 : std_logic_vector(15 DOWNTO 0) := (OTHERS => '0');
  SIGNAL addr : std_logic_vector(24 DOWNTO 0) := (OTHERS => '0');
  SIGNAL data : std_logic_vector(7 DOWNTO 0) := (OTHERS => '0');
  -- clk_video, ce_pixel, hs, vs, de, ioctl_wait, r, g, b, sound
  SUBTYPE bus_t IS std_logic_vector(37 DOWNTO 0);
  SIGNAL q_up, q_a5 : bus_t;
BEGIN
  clk <= NOT clk AFTER 14 ns WHEN NOT stop;

  i_up: ENTITY up.arcadia_core PORT MAP (
    clk => clk, OSD_STATUS => osd, pause_osd => pause, reset => reset, ntsc_pal => '1', swapxy => swapxy,
    swap_controllers => swapc, clk_video => q_up(37), ce_pixel => q_up(36), vga_hs => q_up(35), vga_vs => q_up(34),
    vga_de => q_up(33), ioctl_wait => q_up(32), vga_r => q_up(31 DOWNTO 24), vga_g => q_up(23 DOWNTO 16),
    vga_b => q_up(15 DOWNTO 8), sound => q_up(7 DOWNTO 0), ps2_key => "00000000000", joystick_0 => joy0,
    joystick_1 => joy1, joystick_analog_0 => ana0, joystick_analog_1 => ana1, dpad_analog_en => dpad_en,
    ioctl_download => dl, ioctl_index => x"01", ioctl_wr => wr, ioctl_addr => addr, ioctl_dout => data);

  i_a5: ENTITY a5.arcadia_core PORT MAP (
    clk => clk, OSD_STATUS => osd, pause_osd => pause, reset => reset, ntsc_pal => '1', swapxy => swapxy,
    swap_controllers => swapc, clk_video => q_a5(37), ce_pixel => q_a5(36), vga_hs => q_a5(35), vga_vs => q_a5(34),
    vga_de => q_a5(33), ioctl_wait => q_a5(32), vga_r => q_a5(31 DOWNTO 24), vga_g => q_a5(23 DOWNTO 16),
    vga_b => q_a5(15 DOWNTO 8), sound => q_a5(7 DOWNTO 0), ps2_key => "00000000000", joystick_0 => joy0,
    joystick_1 => joy1, joystick_analog_0 => ana0, joystick_analog_1 => ana1, dpad_analog_en => dpad_en,
    ioctl_download => dl, ioctl_index => x"01", ioctl_wr => wr, ioctl_addr => addr, ioctl_dout => data);

  Stim: PROCESS
    VARIABLE s1, s2 : positive := 4711;
    VARIABLE errors, colours, tones, de : natural := 0;
    VARIABLE dot : std_logic_vector(23 DOWNTO 0) := (OTHERS => '0');
    TYPE rom_t IS ARRAY(0 TO 8191) OF std_logic_vector(7 DOWNTO 0);
    VARIABLE rom : rom_t;
    VARIABLE pc : natural;
    VARIABLE last : std_logic_vector(7 DOWNTO 0) := (OTHERS => '0');
    IMPURE FUNCTION rnd(n : positive) RETURN natural IS
      VARIABLE r : real;
    BEGIN
      uniform(s1, s2, r);
      RETURN natural(floor(r * real(n)));
    END FUNCTION;
    IMPURE FUNCTION bits(n : positive) RETURN std_logic_vector IS
      VARIABLE v : std_logic_vector(n - 1 DOWNTO 0);
    BEGIN
      FOR i IN v'range LOOP
        IF rnd(2) = 1 THEN v(i) := '1'; ELSE v(i) := '0'; END IF;
      END LOOP;
      RETURN v;
    END FUNCTION;
    -- one clock: the outputs settle, then both are read before the next rising edge
    PROCEDURE tick(n : positive := 1) IS
    BEGIN
      FOR i IN 1 TO n LOOP
        WAIT UNTIL falling_edge(clk);
        IF q_up /= q_a5 THEN
          errors := errors + 1;
          ASSERT errors > 10 REPORT "outputs differ" SEVERITY warning;
          ASSERT errors < 1000 REPORT "arcadia_core_tb: FAIL, 1000 clocks differ" SEVERITY failure;
        END IF;
        IF q_a5(33) = '1' THEN de := de + 1; END IF;
        IF q_a5(33) = '1' AND q_a5(31 DOWNTO 8) /= dot THEN colours := colours + 1; dot := q_a5(31 DOWNTO 8); END IF;
        IF q_a5(7 DOWNTO 0) /= last THEN tones := tones + 1; last := q_a5(7 DOWNTO 0); END IF;
      END LOOP;
    END PROCEDURE;
    PROCEDURE put(v : natural) IS
    BEGIN
      rom(pc) := std_logic_vector(to_unsigned(v, 8));
      pc := pc + 1;
    END PROCEDURE;
    -- opcode of an absolute load (12) or store (204), register r
    PROCEDURE absolute(op, r, a : natural) IS
    BEGIN
      put(op + r); put(a / 256); put(a MOD 256);
    END PROCEDURE;
    PROCEDURE cartridge(program, io : boolean) IS
      VARIABLE r : natural;
    BEGIN
      FOR a IN rom'range LOOP
        rom(a) := bits(8);
        IF rom(a) = x"40" OR a = 0 THEN rom(a) := x"0C"; END IF; -- 40 is HALT; byte 0 is no I/O opcode in a known game
      END LOOP;
      IF NOT program THEN RETURN; END IF;
      -- 0000: jump to 0100, out of reach of the I/O writes; a loop up to 17F0; a subroutine at 17F8
      pc := 0; put(16#1F#); put(16#01#); put(16#00#);
      pc := 16#100#;
      WHILE pc < 16#17E0# LOOP
        r := rnd(4);
        CASE rnd(16) IS
          WHEN 0 TO 4 => put(4 + r); put(rnd(256)); absolute(204, r, 16#1800# + rnd(16#D0#));  -- screen, upper half
          WHEN 5 | 6  => put(4 + r); put(rnd(256)); absolute(204, r, 16#1980# + rnd(16#78#));  -- shapes
                         put(4 + r); put(rnd(256)); absolute(204, r, 16#1A00# + rnd(16#D0#));  -- screen, lower half
          WHEN 7      => put(4 + r); put(rnd(256)); absolute(204, r, 16#18F0# + rnd(8));       -- objects
          WHEN 8      => put(4 + r); put(rnd(256)); absolute(204, r, 16#18FC# + rnd(3));       -- scroll, sound
          WHEN 9      => put(4 + r); put(rnd(256)); absolute(204, r, 16#19F8# + rnd(4));       -- modes, colours
          WHEN 10     => IF rnd(2) = 0 THEN absolute(12, r, 16#1908#); ELSE absolute(12, r, 16#1900# + rnd(8)); END IF; -- keypads
                         absolute(204, r, 16#1800# + rnd(16#D0#));
          WHEN 11     => put(16#74# + 2 * rnd(2)); put(16#40#);                                -- flag: stick axis
                         absolute(12, r, 16#19FE# + rnd(2)); absolute(204, r, 16#1800# + rnd(16#D0#));
          WHEN 12     => absolute(12, r, 16#19FC# + rnd(2)); absolute(204, r, 16#1800# + rnd(16#D0#)); -- collisions
          WHEN 13     => CASE rnd(3) IS                                                       -- the chip's RAM, read back
                           WHEN 0      => absolute(12, r, 16#1800# + rnd(16#D0#));
                           WHEN 1      => absolute(12, r, 16#1980# + rnd(16#78#));
                           WHEN OTHERS => absolute(12, r, 16#1A00# + rnd(16#D0#));
                         END CASE;
                         absolute(204, r, 16#1800# + rnd(16#D0#));
          WHEN 14     => absolute(12, r, rnd(16#1800#)); absolute(204, r, 16#1800# + rnd(16#D0#)); -- cartridge
          WHEN OTHERS => put(16#3F#); put(16#17#); put(16#F8#);                               -- call
                         IF io THEN put(16#B0# + 16#40# * rnd(2) + r); put(16#D4# + r); put(rnd(256)); END IF;
        END CASE;
      END LOOP;
      WHILE pc < 16#17F0# LOOP put(16#C0#); END LOOP;
      put(16#1F#); put(16#01#); put(16#00#);
      pc := 16#17F8#; put(16#17#);
    END PROCEDURE;
  BEGIN
    reset <= '1'; tick(20);
    reset <= '0'; tick(100);
    FOR g IN 1 TO GAMES LOOP
      cartridge(g MOD 3 /= 0, g MOD 3 = 2);
      dl <= '1'; tick(40);
      FOR a IN 0 TO 8191 LOOP
        addr <= std_logic_vector(to_unsigned(a, 25));
        data <= rom(a);
        tick;
        wr <= '1'; tick;
        wr <= '0'; tick(3);
      END LOOP;
      tick(rnd(60) + 1);
      dl <= '0';
      swapxy <= bits(1)(0); swapc <= bits(1)(0); dpad_en <= bits(1)(0); pause <= '1';
      FOR k IN 1 TO CLOCKS / 1000 LOOP
        IF rnd(4) = 0 THEN joy0 <= bits(32) AND bits(32); joy1 <= bits(32) AND bits(32); END IF;
        IF rnd(4) = 0 THEN ana0 <= bits(16); ana1 <= bits(16); END IF;
        IF rnd(16) = 0 THEN osd <= '1'; ELSE osd <= '0'; END IF;
        IF rnd(400) = 0 THEN reset <= '1'; tick(rnd(50) + 1); reset <= '0'; END IF;
        tick(1000);
      END LOOP;
      osd <= '0';
    END LOOP;
    REPORT "arcadia_core_tb: " & integer'image(de) & " clocks in the picture, " & integer'image(colours) & " colour changes, " &
           integer'image(tones) & " sound changes, " & integer'image(errors) & " differences";
    ASSERT de > 0 AND colours > GAMES * 100 AND tones > GAMES REPORT "arcadia_core_tb: FAIL, no picture or no sound" SEVERITY failure;
    ASSERT errors = 0 REPORT "arcadia_core_tb: FAIL" SEVERITY failure;
    REPORT "arcadia_core_tb: PASS";
    stop <= true;
    WAIT;
  END PROCESS;
END ARCHITECTURE;
