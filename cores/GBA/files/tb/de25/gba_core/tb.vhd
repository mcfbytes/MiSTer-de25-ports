-- SPDX-License-Identifier: GPL-3.0-or-later
-- gba_top with models of its memories, built on upstream's VHDL and on the DE25 copies (gba_core.sh). Each run writes
-- every request, pixel, sample and savestate word to a trace.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb is
   generic (HEXFILE : string; TRACE : string; PART : integer := 0; MAXCLK : integer := 4000000; HD : integer := 0);
end entity;

architecture sim of tb is
   signal clk : std_logic := '0';
   signal run, run2 : boolean := true;
   signal now_clk : integer := 0;
   signal on_s, save_state, load_state, load_done : std_logic := '0';

   signal rd_ena, rd_done, b_rnw, b_ena, b_done, s_rnw, s_ena, s_act, s_done : std_logic := '0';
   signal rd_addr : std_logic_vector(24 downto 0);
   signal rd_data, rd_second, b_din, b_dout : std_logic_vector(31 downto 0) := (others => '0');
   signal b_adr, s_adr, l_adr : std_logic_vector(25 downto 0);
   signal s_din, s_dout, l_data : std_logic_vector(63 downto 0) := (others => '0');
   signal s_be : std_logic_vector(7 downto 0);
   signal bios_a : std_logic_vector(11 downto 0) := (others => '0');
   signal bios_d : std_logic_vector(31 downto 0) := (others => '0');
   signal bios_w : std_logic := '0';
   signal pix_a : integer range 0 to 38399;
   signal pix_d : std_logic_vector(17 downto 0);
   signal pix_we, l_req, l_done : std_logic := '0';
   signal snd_l, snd_r : std_logic_vector(15 downto 0);
   signal missing : std_logic_vector(31 downto 0);
   signal hd_s, eeprom, sram, flash : std_logic;

   type mem32 is array (natural range <>) of std_logic_vector(31 downto 0);
   type mem64 is array (natural range <>) of std_logic_vector(63 downto 0);

   -- the cartridge's contents: a function of the address
   function rom(a : unsigned(24 downto 0)) return std_logic_vector is
      variable x : unsigned(31 downto 0) := resize(a, 32);
   begin
      x := x xor shift_left(x, 7) xor x"3C6EF372";
      x := x + shift_left(x, 11);
      x := x xor shift_right(x, 9);
      return std_logic_vector(x);
   end function;
begin
   clk  <= not clk after 5 ns when run and run2 else '0';
   hd_s <= '1' when HD = 1 else '0';

   dut : entity work.gba_top
   generic map
   (
      Softmap_GBA_FLASH_ADDR => 0, Softmap_GBA_EEPROM_ADDR => 0, Softmap_GBA_WRam_ADDR => 131072,
      Softmap_GBA_Gamerom_ADDR => 196608, Softmap_SaveState_ADDR => 58720256, Softmap_Rewind_ADDR => 33554432,
      turbosound => '1'
   )
   port map
   (
      clk100 => clk, GBA_on => on_s, GBA_lockspeed => '0', GBA_cputurbo => '0', GBA_flash_1m => '0',
      CyclePrecalc => x"0064", Underclock => "00", MaxPakAddr => (others => '1'), CyclesMissing => missing,
      SramFlashEnable => '1', memory_remap => '0', matrix_mapper => '0', increaseSSHeaderCount => '0',
      save_state => save_state, load_state => load_state, interframe_blend => "01", maxpixels => '0',
      shade_mode => "010", hdmode2x_bg => hd_s, hdmode2x_obj => hd_s, specialmodule => '0', solar_in => "000",
      tilt => '0', rewind_on => '0', rewind_active => '0', savestate_number => 0,
      RTC_timestampNew => '0', RTC_timestampIn => (others => '0'), RTC_timestampSaved => (others => '0'),
      RTC_savedtimeIn => (others => '0'), RTC_saveLoaded => '0',
      cheat_clear => '0', cheats_enabled => '0', cheat_on => '0', cheat_in => (others => '0'),
      sdram_read_ena => rd_ena, sdram_read_done => rd_done, sdram_read_addr => rd_addr, sdram_read_data => rd_data,
      sdram_second_dword => rd_second,
      bus_out_Din => b_din, bus_out_Dout => b_dout, bus_out_Adr => b_adr, bus_out_rnw => b_rnw, bus_out_ena => b_ena,
      bus_out_done => b_done,
      SAVE_out_Din => s_din, SAVE_out_Dout => s_dout, SAVE_out_Adr => s_adr, SAVE_out_rnw => s_rnw, SAVE_out_ena => s_ena,
      SAVE_out_active => s_act, SAVE_out_be => s_be, SAVE_out_done => s_done,
      bios_wraddr => bios_a, bios_wrdata => bios_d, bios_wr => bios_w,
      save_eeprom => eeprom, save_sram => sram, save_flash => flash, load_done => load_done,
      KeyA => '1', KeyB => '0', KeySelect => '0', KeyStart => '1', KeyRight => '0', KeyLeft => '0', KeyUp => '1',
      KeyDown => '0', KeyR => '0', KeyL => '1', AnalogTiltX => (others => '0'), AnalogTiltY => (others => '0'),
      GBA_BusAddr => (others => '0'), GBA_BusRnW => '0', GBA_BusACC => "00", GBA_BusWriteData => (others => '0'),
      GBA_Bus_written => '0',
      pixel_out_addr => pix_a, pixel_out_data => pix_d, pixel_out_we => pix_we,
      largeimg_out_addr => l_adr, largeimg_out_data => l_data, largeimg_out_req => l_req, largeimg_out_done => l_done,
      largeimg_newframe => '0', largeimg_singlebuf => '0',
      sound_out_left => snd_l, sound_out_right => snd_r
   );

   -- load the program, then switch the console on; PART 2 saves a state, runs on, and loads it back
   process
      file f : text open read_mode is HEXFILE;
      variable l : line;
      variable v : std_logic_vector(31 downto 0);
      variable a : integer := 0;
      variable quiet : integer;
   begin
      wait until rising_edge(clk);
      while not endfile(f) loop
         readline(f, l); hread(l, v);
         bios_a <= std_logic_vector(to_unsigned(a, 12)); bios_d <= v; bios_w <= '1';
         wait until rising_edge(clk);
         a := a + 1;
      end loop;
      bios_w <= '0';
      for i in 1 to 100 loop wait until rising_edge(clk); end loop;
      on_s <= '1';
      if PART = 2 then
         for k in 0 to 1 loop
            for i in 1 to 150000 loop wait until rising_edge(clk); end loop;
            if k = 0 then save_state <= '1'; else load_state <= '1'; end if;
            wait until rising_edge(clk) and s_ena = '1';
            save_state <= '0'; load_state <= '0';
            quiet := 0;
            while quiet < 4000 loop
               wait until rising_edge(clk);
               if s_ena = '1' then quiet := 0; else quiet := quiet + 1; end if;
            end loop;
         end loop;
         for i in 1 to 100000 loop wait until rising_edge(clk); end loop;
         report "END part 2 at clock " & integer'image(now_clk);
         run2 <= false;
      end if;
      wait;
   end process;

   -- the memories: a done some clocks after each request, 5 to 21 as rtl/sdram.sv takes
   process (clk)
      variable ewram : mem32(0 to 65535) := (others => x"00000000");
      variable saves : mem32(0 to 32767) := (others => x"FFFFFFFF");
      variable state : mem64(0 to 65535) := (others => (others => '0'));
      variable rc, bc, sc, lc : integer := 0;
      variable ra : unsigned(24 downto 0);
      variable seed : unsigned(15 downto 0) := x"ACE1";
      variable i : integer;
      file f : text open write_mode is TRACE;
      variable l : line;
      variable ol, orr : std_logic_vector(15 downto 0) := (others => '0');
      variable om : std_logic_vector(31 downto 0) := (others => '0');
   begin
      if rising_edge(clk) then
         now_clk <= now_clk + 1;
         seed := seed(14 downto 0) & (seed(15) xor seed(13) xor seed(12) xor seed(10));
         rd_done <= '0'; b_done <= '0'; s_done <= '0'; l_done <= '0';

         if rc > 0 then
            rc := rc - 1;
            if rc = 0 then
               rd_done <= '1'; rd_data <= rom(ra); rd_second <= rom(ra xor "0000000000000000000000001");
            end if;
         end if;
         if rd_ena = '1' then
            ra := unsigned(rd_addr); rc := 9 + to_integer(seed(3 downto 2) & seed(6));
            write(l, string'("R ")); hwrite(l, "000" & rd_addr & "0000"); write(l, now_clk, right, 10); writeline(f, l);
         end if;

         if bc > 0 then
            bc := bc - 1;
            if bc = 0 then b_done <= '1'; end if;
         end if;
         if b_ena = '1' then
            i := to_integer(unsigned(b_adr));
            write(l, string'("B ") & std_logic'image(b_rnw)(2) & " "); hwrite(l, "00" & b_adr); write(l, string'(" "));
            if b_rnw = '0' then hwrite(l, b_din); end if;
            write(l, now_clk, right, 10); writeline(f, l);
            if i >= 131072 then
               if b_rnw = '1' then b_dout <= ewram(i mod 65536); else ewram(i mod 65536) := b_din; end if;
            else
               if b_rnw = '1' then b_dout <= saves(i mod 32768); else saves(i mod 32768) := b_din; end if;
            end if;
            if b_rnw = '1' then bc := 8 + to_integer(seed(4 downto 2)); else bc := 4 + to_integer(seed(3 downto 2)); end if;
            if b_rnw = '0' and b_din = x"0600D07E" then
               report "END at clock " & integer'image(now_clk); run <= false;
            end if;
         end if;

         if sc > 0 then
            sc := sc - 1;
            if sc = 0 then s_done <= '1'; end if;
         end if;
         if s_ena = '1' then
            i := (to_integer(unsigned(s_adr)) / 2) mod 65536;
            write(l, string'("S ") & std_logic'image(s_rnw)(2) & " "); hwrite(l, "00" & s_adr); write(l, string'(" "));
            if s_rnw = '0' then hwrite(l, s_din); hwrite(l, s_be); end if;
            write(l, now_clk, right, 10); writeline(f, l);
            if s_rnw = '1' then
               s_dout <= state(i);
            else
               for b in 0 to 7 loop
                  if s_be(b) = '1' then state(i)(8 * b + 7 downto 8 * b) := s_din(8 * b + 7 downto 8 * b); end if;
               end loop;
            end if;
            sc := 6;
         end if;

         if lc > 0 then
            lc := lc - 1;
            if lc = 0 then l_done <= '1'; end if;
         end if;
         if l_req = '1' then
            write(l, string'("L ")); hwrite(l, "00" & l_adr); write(l, string'(" ")); hwrite(l, l_data);
            writeline(f, l);
            lc := 5;
         end if;

         if pix_we = '1' then
            write(l, string'("P ") & integer'image(pix_a) & " "); hwrite(l, "00" & pix_d); write(l, now_clk, right, 10);
            writeline(f, l);
         end if;
         if snd_l /= ol or snd_r /= orr then
            ol := snd_l; orr := snd_r;
            write(l, string'("A ")); hwrite(l, snd_l); write(l, string'(" ")); hwrite(l, snd_r); write(l, now_clk, right, 10);
            writeline(f, l);
         end if;
         if now_clk >= MAXCLK then report "END: out of clocks"; run <= false; end if;
      end if;
   end process;
end architecture;
