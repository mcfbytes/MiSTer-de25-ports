-- SPDX-License-Identifier: GPL-3.0-or-later
-- Bench for de25/rtl/vc4000_core_a5.vhd, run by tb/de25/vc4000_core.sh (libraries: up = upstream's text, a5 = ours).
--   mode 0  both cores load the same programs, one after another; compared on every clock: every output, the CPU's bus
--           (the port dbg that vc4000_core.sh adds to both texts) and the byte of each read. The first program starts
--           with HEAD: it reads all pages of the cartridge, writes and reads back the RAM above and fills the 2636.
--           Then, and in the others from the start, random instructions; branches go forward only.
--   mode 2  as mode 0, with BARS: a program that writes one byte of the 2636's background all the time, so that some
--           writes fall one dot before the video side takes that byte (a stalled write repeats every 4 dots)
--   mode 1  a program that switches the noise on: our core's sound must move with no reset_na pulse
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
LIBRARY up;
LIBRARY a5;

ENTITY vc4000_core_tb IS
  GENERIC (
    mode   : natural := 0;
    seed   : natural := 1;
    clocks : natural := 1700000;   -- of the first program; a frame is 227 * 312 * 8 = 566592 clocks
    progs  : natural := 6;         -- programs in mode 0
    later  : natural := 200000);   -- clocks of each program after the first
END ENTITY vc4000_core_tb;

ARCHITECTURE bench OF vc4000_core_tb IS
  SUBTYPE byte IS std_logic_vector(7 DOWNTO 0);
  TYPE arr_byte IS ARRAY(natural RANGE <>) OF byte;

  -- mode 1: CPSL FF; PPSU 20 (no interrupts); LODI,R0 08; STRA,R0 1E80 (noise on, volume 0); BCTR,UN itself
  CONSTANT NOISE : arr_byte(0 TO 10) :=
    (x"75",x"FF",x"76",x"20",x"04",x"08",x"CC",x"1E",x"80",x"1B",x"7E");

  -- mode 0, from address 0. Interrupts return at 0003. 1800 and 1802 hold the pointers of the two indexed loops.
  CONSTANT HEAD : arr_byte(0 TO 90) :=
    (x"1F",x"00",x"10",x"37",                                  -- 0000 BCTA,UN 0010; 0003 RETE,UN
     x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",x"C0",
     x"76",x"20",x"04",x"08",x"CC",x"1E",x"80",                -- 0010 PPSU 20 (no interrupts); 1E80 <= 08 (noise on)
     x"04",x"00",x"CC",x"18",x"00",x"CC",x"18",x"01",          -- 0017 the read pointer 0000
     x"04",x"20",x"CC",x"18",x"02",x"04",x"00",x"CC",x"18",x"03",  -- 001F the write pointer 2000
     x"05",x"00",x"07",x"04",                                  -- 0029 LODI,R1 00; 002B page: LODI,R3 04
     x"85",x"25",x"2D",x"F8",x"00",x"D0",                      -- 002D byte: ADDI,R1 25; EORA,R0 *1800,R1; RRL,R0
     x"CD",x"F8",x"02",x"8D",x"F8",x"02",x"CC",x"1F",x"C6",    -- 0033 STRA,R0 *1802,R1; ADDA,R0 *1802,R1; STRA,R0 1FC6
     x"FB",x"6F",x"0E",x"18",x"00",x"86",x"01",x"CE",x"18",x"00",  -- 003C BDRR,R3 byte; the next page
     x"86",x"20",x"CE",x"18",x"02",x"E6",x"40",x"98",x"5C",    -- 0046 COMI,R2 40; BCFR,EQ page
     x"05",x"00",x"0D",x"62",x"00",x"CD",x"7F",x"00",x"D9",x"78",  -- 004F 1F00-1FFF <= 0200-02FF
     x"74",x"20");                                             -- 0059 CPSU 20 (interrupts on)

  -- mode 2: BCTA,UN 0008; 0003 RETE,UN (an interrupt can come first); PPSU 20; 1FC6 <= 78 (background on);
  -- then this block over and over from 0010: 1F8B <= R0 three times, R0 + 25
  CONSTANT BARS : arr_byte(0 TO 14) :=
    (x"1F",x"00",x"08",x"37",x"C0",x"C0",x"C0",x"C0",x"76",x"20",x"04",x"78",x"CC",x"1F",x"C6");
  CONSTANT BAR  : arr_byte(0 TO 10) := (x"CC",x"1F",x"8B",x"CC",x"1F",x"8B",x"CC",x"1F",x"8B",x"84",x"25");

  FUNCTION step(r : unsigned(30 DOWNTO 0)) RETURN unsigned IS  -- x^31 + x^28 + 1, eight shifts
    VARIABLE v : unsigned(30 DOWNTO 0) := r;
  BEGIN
    FOR i IN 1 TO 8 LOOP
      v:=v(29 DOWNTO 0) & (v(30) XOR v(27));
    END LOOP;
    RETURN v;
  END FUNCTION step;

  SIGNAL clk : std_logic := '0';
  SIGNAL stop : boolean := false;
  SIGNAL cmp : boolean := false;
  SIGNAL dl,wr : std_logic := '0';
  SIGNAL ad : std_logic_vector(24 DOWNTO 0) := (OTHERS => '0');
  SIGNAL da : byte := x"00";
  SIGNAL opts : std_logic_vector(3 DOWNTO 0) := "0000";
  SIGNAL joy0,joy1 : std_logic_vector(31 DOWNTO 0) := (OTHERS => '0');
  SIGNAL ana0,ana1 : std_logic_vector(15 DOWNTO 0) := (OTHERS => '0');
  -- clk_video & ce & r & g & b & hs & vs & de & sound & wait
  SUBTYPE outs IS std_logic_vector(37 DOWNTO 0);
  SIGNAL o_up,o_a5 : outs;
  -- the CPU's bus: 33:19 ad, 18:11 dw, 10 req, 9 ack, 8 wr, 7:0 dr
  SIGNAL d_up,d_a5 : std_logic_vector(33 DOWNTO 0);
BEGIN

  clk<=NOT clk AFTER 14 ns WHEN NOT stop ELSE '0';

  g_up: IF mode/=1 GENERATE
    i_up: ENTITY up.vc4000_core
      PORT MAP (
        clk => clk, reset => '0', ntsc_pal => '1', swap => opts(0), swapxy => opts(1), integ => opts(2),
        bright => opts(3), clk_video => o_up(37), ce_pixel => o_up(36), vga_r => o_up(35 DOWNTO 28),
        vga_g => o_up(27 DOWNTO 20), vga_b => o_up(19 DOWNTO 12), vga_hs => o_up(11), vga_vs => o_up(10),
        vga_de => o_up(9), sound => o_up(8 DOWNTO 1), ps2_key => "00000000000", joystick_0 => joy0,
        joystick_1 => joy1, joystick_analog_0 => ana0, joystick_analog_1 => ana1, ioctl_download => dl,
        ioctl_index => x"01", ioctl_wr => wr, ioctl_addr => ad, ioctl_dout => da, ioctl_wait => o_up(0), dbg => d_up);
  END GENERATE g_up;

  i_a5: ENTITY a5.vc4000_core
    PORT MAP (
      clk => clk, reset => '0', ntsc_pal => '1', swap => opts(0), swapxy => opts(1), integ => opts(2),
      bright => opts(3), clk_video => o_a5(37), ce_pixel => o_a5(36), vga_r => o_a5(35 DOWNTO 28),
      vga_g => o_a5(27 DOWNTO 20), vga_b => o_a5(19 DOWNTO 12), vga_hs => o_a5(11), vga_vs => o_a5(10),
      vga_de => o_a5(9), sound => o_a5(8 DOWNTO 1), ps2_key => "00000000000", joystick_0 => joy0,
      joystick_1 => joy1, joystick_analog_0 => ana0, joystick_analog_1 => ana1, ioctl_download => dl,
      ioctl_index => x"01", ioctl_wr => wr, ioctl_addr => ad, ioctl_dout => da, ioctl_wait => o_a5(0), dbg => d_a5);

  Drive: PROCESS IS
    VARIABLE r : unsigned(30 DOWNTO 0) := to_unsigned(seed,31);
    VARIABLE b,b2 : byte;
    VARIABLE k,o,t,len : natural := 0;
    VARIABLE rom : arr_byte(0 TO 8191);
    PROCEDURE rnd IS BEGIN r:=step(r); b:=std_logic_vector(r(7 DOWNTO 0)); END PROCEDURE rnd;
  BEGIN
    FOR i IN 1 TO 100 LOOP WAIT UNTIL rising_edge(clk); END LOOP;
    FOR p IN 1 TO progs LOOP
      EXIT WHEN mode/=0 AND p>1;
      rom:=(OTHERS => x"C0");
      rom(HEAD'range):=HEAD;
      IF p>1 THEN rom(2):=x"5B"; END IF;                          -- straight to the random part
      k:=HEAD'length;
      WHILE k<8189 LOOP
        rnd;
        o:=to_integer(unsigned(b));
        IF o/4=5 OR o/4=13 THEN o:=16#C0#; END IF;                -- no RETC, RETE
        IF o=16#40# OR o=16#9B# OR o=16#BB# OR o=16#9F# OR o=16#BF# THEN o:=16#C0#; END IF;  -- no HALT, ZBRR, BXA
        rom(k):=std_logic_vector(to_unsigned(o,8));
        rnd;
        CASE (o/4) MOD 4 IS
          WHEN 0 => len:=1;
          WHEN 1 => len:=2;
            rom(k+1):=b;
          WHEN 2 => len:=2;                                        -- relative, 0 to 31 ahead, direct
            rom(k+1):="000" & b(4 DOWNTO 0);
          WHEN OTHERS => len:=3;
            IF (o/8) MOD 4=3 THEN                                  -- a branch, 0 to 15 ahead
              t:=(k+3+to_integer(unsigned(b(3 DOWNTO 0)))) MOD 8192;
              rom(k+1):=std_logic_vector(to_unsigned(t/256,8));
              rom(k+2):=std_logic_vector(to_unsigned(t MOD 256,8));
            ELSE
              b2:=b;
              rnd;
              rom(k+2):=b;
              IF o/16=12 THEN b2(4 DOWNTO 3):="11"; b2(7):='0'; END IF;  -- STRA: 1800-1FFF
              rom(k+1):=b2;
            END IF;
        END CASE;
        k:=k+len;
      END LOOP;
      IF mode=1 THEN rom:=(OTHERS => x"C0"); rom(NOISE'range):=NOISE; END IF;
      IF mode=2 THEN
        rom:=(OTHERS => x"C0");
        rom(BARS'range):=BARS;
        FOR i IN 0 TO 39 LOOP rom(16+11*i TO 26+11*i):=BAR; END LOOP;
        rom(456 TO 458):=(x"1F",x"00",x"10");
      END IF;
      dl<='1';
      cmp<=false;
      FOR i IN rom'range LOOP
        ad<=std_logic_vector(to_unsigned(i,25));
        da<=rom(i);
        wr<='1';
        WAIT UNTIL rising_edge(clk);
        wr<='0';
        FOR j IN 1 TO 3 LOOP WAIT UNTIL rising_edge(clk); END LOOP;
      END LOOP;
      dl<='0';
      cmp<=true;
      k:=clocks;
      IF p>1 THEN k:=later; END IF;
      FOR i IN 1 TO k LOOP
        IF i MOD 20000=0 THEN
          r:=step(r); joy0<='0' & std_logic_vector(r);
          r:=step(r); joy1<='0' & std_logic_vector(r);
          r:=step(r); ana0<=std_logic_vector(r(15 DOWNTO 0)); ana1<=std_logic_vector(r(30 DOWNTO 15));
          r:=step(r); opts<=std_logic_vector(r(3 DOWNTO 0));
        END IF;
        WAIT UNTIL rising_edge(clk);
      END LOOP;
    END LOOP;
    stop<=true;
    WAIT;
  END PROCESS Drive;

  Judge: PROCESS IS
    VARIABLE n,moves,lit : natural := 0;
    VARIABLE last : byte := x"00";
    TYPE arr_bool IS ARRAY(0 TO 32767) OF boolean;
    VARIABLE rd,wt : arr_bool := (OTHERS => false);
    VARIABLE rom_rd,ram_rb,pvi_wt,a : natural := 0;
    VARIABLE due : boolean := false;   -- the last clock granted a read: dr is taken now
  BEGIN
    LOOP
      WAIT UNTIL falling_edge(clk) OR stop;
      EXIT WHEN stop;
      n:=n+1;
      IF mode/=1 THEN
        ASSERT o_up=o_a5 REPORT "FAIL vc4000_core_tb: an output differs at clock " & integer'image(n) SEVERITY failure;
        ASSERT d_up(33 DOWNTO 8)=d_a5(33 DOWNTO 8)
          REPORT "FAIL vc4000_core_tb: the CPU's bus differs at clock " & integer'image(n) SEVERITY failure;
        ASSERT NOT due OR d_up(7 DOWNTO 0)=d_a5(7 DOWNTO 0)
          REPORT "FAIL vc4000_core_tb: a byte read differs at clock " & integer'image(n) SEVERITY failure;
        due:=cmp AND d_a5(10 DOWNTO 8)="110";
        IF cmp AND d_a5(10 DOWNTO 9)="11" THEN
          a:=to_integer(unsigned(d_a5(33 DOWNTO 19)));
          IF d_a5(8)='1' THEN
            IF NOT wt(a) AND a/256=31 THEN pvi_wt:=pvi_wt+1; END IF;
            wt(a):=true;
          ELSIF NOT rd(a) THEN
            rd(a):=true;
            IF a<8192 THEN rom_rd:=rom_rd+1; ELSIF wt(a) THEN ram_rb:=ram_rb+1; END IF;
          END IF;
        END IF;
        IF cmp AND o_a5(35 DOWNTO 12)/=(35 DOWNTO 12 => '0') THEN lit:=lit+1; END IF;
      ELSIF cmp THEN
        IF o_a5(8 DOWNTO 1)/=last THEN moves:=moves+1; END IF;
        last:=o_a5(8 DOWNTO 1);
      END IF;
    END LOOP;
    IF mode/=1 THEN
      ASSERT lit>0 REPORT "FAIL vc4000_core_tb: no picture, the program showed nothing" SEVERITY failure;
      ASSERT mode=2 OR (rom_rd>1000 AND ram_rb>100 AND pvi_wt>200)
        REPORT "FAIL vc4000_core_tb: too little covered: " & integer'image(rom_rd) & " cartridge bytes read, " &
          integer'image(ram_rb) & " RAM bytes read back, " & integer'image(pvi_wt) & " 2636 addresses written" SEVERITY failure;
      REPORT "PASS vc4000_core_tb: same outputs and CPU bus on " & integer'image(n) & " clocks, seed " & integer'image(seed) &
        ": " & integer'image(rom_rd) & " cartridge bytes read, " & integer'image(ram_rb) & " RAM bytes read back, " &
        integer'image(pvi_wt) & " 2636 addresses written";
    ELSE
      ASSERT moves>10 REPORT "FAIL vc4000_core_tb: the noise is silent" SEVERITY failure;
      REPORT "PASS vc4000_core_tb: the noise moved " & integer'image(moves) & " times";
    END IF;
    WAIT;
  END PROCESS Judge;

END ARCHITECTURE bench;
