-- SPDX-License-Identifier: GPL-3.0-or-later
-- The overlay: upstream's rtl/OVO.vhd (library up) on the pixel clock beside de25/rtl/OVO_a5.vhd on clk_sys with its
-- enable, on random positions, texts and colours (tb/de25/coco3_ghdl.sh). lit counts pixels of a character.
LIBRARY ieee; USE ieee.std_logic_1164.ALL; USE ieee.numeric_std.ALL; USE ieee.math_real.ALL;
LIBRARY up;
ENTITY coco3_ovo_tb IS END;
ARCHITECTURE sim OF coco3_ovo_tb IS
  SIGNAL clk, pix, ce, ena : std_logic := '0';
  SIGNAL div : unsigned(1 DOWNTO 0) := "00";
  SIGNAL r, g, b, r1, g1, b1, r2, g2, b2 : unsigned(7 DOWNTO 0) := x"00";
  SIGNAL h : unsigned(10 DOWNTO 0) := (OTHERS => '0');
  SIGNAL v : unsigned(9 DOWNTO 0) := (OTHERS => '0');
  SIGNAL a0, a1 : unsigned(159 DOWNTO 0) := (OTHERS => '0');
  SIGNAL done : boolean := false;
BEGIN
  clk <= NOT clk AFTER 8 ns WHEN NOT done;
  ce <= '1' WHEN div = "01" ELSE '0';
  PROCESS(clk) BEGIN
    IF rising_edge(clk) THEN
      div <= div + 1;
      IF div = "01" OR div = "10" THEN pix <= '1'; ELSE pix <= '0'; END IF;
    END IF;
  END PROCESS;
  old : ENTITY up.ovo GENERIC MAP (COLS => 32, LINES => 23)
    PORT MAP (r, g, b, pix, h, v, r1, g1, b1, ena, a0, a1);
  copy : ENTITY work.ovo GENERIC MAP (COLS => 32, LINES => 23)
    PORT MAP (r, g, b, clk, ce, h, v, r2, g2, b2, ena, a0, a1);
  PROCESS
    VARIABLE s1 : positive := 7; VARIABLE s2 : positive := 11; VARIABLE x : real;
    VARIABLE n, bad, lit : natural := 0;
    IMPURE FUNCTION rnd(m : positive) RETURN natural IS
    BEGIN uniform(s1, s2, x); RETURN natural(floor(x * real(m))); END;
  BEGIN
    FOR p IN 1 TO 300000 LOOP
      WAIT UNTIL falling_edge(clk) AND div = "00";    -- the pixel clock has fallen
      r <= to_unsigned(rnd(64), 8); g <= to_unsigned(rnd(64), 8); b <= to_unsigned(rnd(64), 8);
      IF rnd(40) = 0 THEN h <= (OTHERS => '0'); v <= (OTHERS => '0');
      ELSE h <= to_unsigned(rnd(300), 11); v <= to_unsigned(30 + rnd(220), 10); END IF;
      IF rnd(50) = 0 THEN ena <= '0'; ELSE ena <= '1'; END IF;
      IF rnd(20) = 0 THEN
        FOR i IN 0 TO 159 LOOP
          IF rnd(2) = 0 THEN a0(i) <= '0'; ELSE a0(i) <= '1'; END IF;
          IF rnd(2) = 0 THEN a1(i) <= '0'; ELSE a1(i) <= '1'; END IF;
        END LOOP;
      END IF;
      FOR k IN 0 TO 3 LOOP
        WAIT UNTIL falling_edge(clk); WAIT FOR 2 ns;
        IF p > 4000 THEN
          n := n + 1;
          IF r1 /= r2 OR g1 /= g2 OR b1 /= b2 THEN
            bad := bad + 1;
            IF bad < 4 THEN REPORT "differs: " & integer'image(to_integer(r1)) & " " & integer'image(to_integer(r2)) & " at " & time'image(now); END IF;
          END IF;
          IF r2 = x"FF" THEN lit := lit + 1; END IF;
        END IF;
        EXIT WHEN k = 2;
      END LOOP;
    END LOOP;
    IF bad = 0 AND lit > 50000 THEN REPORT "OVO PASS " & integer'image(n) & " comparisons, " & integer'image(lit) & " lit";
    ELSE REPORT "OVO BAD " & integer'image(bad) & " differences of " & integer'image(n) & ", " & integer'image(lit) & " lit"; END IF;
    done <= true; WAIT;
  END PROCESS;
END;
