-- SPDX-License-Identifier: GPL-3.0-or-later
-- The hard disk interface with its sector buffer in a5_tdp (de25/rtl/hdd_a5.vhd) against upstream's, in lockstep
-- (tb/de25/apple2_bench.sh hdd): random register cycles from the 6502's side, random sector traffic from the host's.
-- The two never write the buffer at once, as in the machine, where the 6502 waits.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity apple2_hdd_tb is end apple2_hdd_tb;

architecture tb of apple2_hdd_tb is
  signal clk, run : std_logic := '1';
  signal io_sel, dev_sel, rst, rd, mnt, prot, ram_we, rd0, rd1, wr0, wr1 : std_logic := '0';
  signal a : unsigned(15 downto 0) := (others => '0');
  signal d, ram_di, q0, do0 : unsigned(7 downto 0) := (others => '0');
  signal q1, do1 : std_logic_vector(7 downto 0);
  signal ram_addr : unsigned(8 downto 0) := (others => '0');
  signal sec0 : unsigned(15 downto 0);
  signal sec1 : std_logic_vector(15 downto 0);
begin
  clk <= not clk after 35 ns when run = '1' else '0';

  ref : entity work.hdd_ref port map (CLK_14M => clk, IO_SELECT => io_sel, DEVICE_SELECT => dev_sel, RESET => rst, A => a, RD => rd,
    D_IN => d, D_OUT => q0, sector => sec0, hdd_read => rd0, hdd_write => wr0, hdd_mounted => mnt, hdd_protect => prot,
    ram_addr => ram_addr, ram_di => ram_di, ram_do => do0, ram_we => ram_we);
  dut : entity work.hdd port map (CLK_14M => clk, IO_SELECT => io_sel, DEVICE_SELECT => dev_sel, RESET => rst, A => std_logic_vector(a), RD => rd,
    D_IN => std_logic_vector(d), D_OUT => q1, sector => sec1, hdd_read => rd1, hdd_write => wr1, hdd_mounted => mnt, hdd_protect => prot,
    ram_addr => std_logic_vector(ram_addr), ram_di => std_logic_vector(ram_di), ram_do => do1, ram_we => ram_we);

  stim : process
    variable l : unsigned(31 downto 0) := X"6502C0F8";
    variable bad, reads : natural := 0;
    procedure step is   -- compare before the falling edge's changes, then let one clock pass
    begin
      wait until falling_edge(clk);
      if q1 /= std_logic_vector(q0) or do1 /= std_logic_vector(do0) or sec1 /= std_logic_vector(sec0) or rd0 /= rd1 or wr0 /= wr1 then
        bad := bad + 1;
        assert bad > 5 report "FAIL: the outputs differ at " & time'image(now) severity warning;
      end if;
      for i in 1 to 9 loop l := l(30 downto 0) & (l(31) xor l(21) xor l(1) xor l(0)); end loop;
    end procedure;
    procedure cyc(reg : natural; r : std_logic; v : unsigned(7 downto 0)) is
    begin
      a <= X"C0F0" + reg; rd <= r; d <= v; dev_sel <= '1';
      for i in 1 to 7 loop step; end loop;
      if reg = 8 and r = '1' then reads := reads + 1; end if;
      dev_sel <= '0';
      for i in 1 to 7 loop step; end loop;
    end procedure;
  begin
    rst <= '1';
    wait until falling_edge(clk); wait until falling_edge(clk);
    rst <= '0'; mnt <= '1';
    cyc(3, '0', X"70"); cyc(2, '0', X"02"); cyc(0, '1', X"00");
    for i in 0 to 511 loop   -- the host fills the buffer, so nothing is undefined
      ram_addr <= to_unsigned(i, 9); ram_di <= l(7 downto 0); ram_we <= '1'; step; ram_we <= '0'; step;
    end loop;
    for n in 1 to 40 loop
      cyc(2, '0', "0000000" & l(3)); cyc(0, '1', X"00");
      for i in 0 to 700 loop
        case to_integer(l(12 downto 10)) is
          when 0 | 1 | 2 => cyc(8, '1', l(7 downto 0));
          when 3 | 4     => cyc(8, '0', l(7 downto 0));
          when 5         => cyc(to_integer(l(16 downto 13)), l(17), l(7 downto 0));
          when 6         => ram_addr <= l(26 downto 18); ram_di <= l(7 downto 0); ram_we <= '1'; step; ram_we <= '0'; step;
          when others    => io_sel <= '1'; a <= X"C7" & l(25 downto 18); rd <= '1'; step; step; io_sel <= '0'; step;
        end case;
      end loop;
      prot <= l(5); cyc(3, '0', X"70"); cyc(2, '0', X"02"); cyc(0, '1', X"00");
      if n mod 10 = 0 then rst <= '1'; step; step; rst <= '0'; cyc(3, '0', X"70"); end if;
    end loop;
    assert bad /= 0 or reads < 1000 report "PASS " & integer'image(reads) & " reads of C0F8" severity note;
    assert bad = 0 and reads >= 1000 report "FAIL " & integer'image(bad) & " clocks differ" severity warning;
    run <= '0';
    wait;
  end process;
end tb;
