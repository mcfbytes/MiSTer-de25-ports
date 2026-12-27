-- SPDX-License-Identifier: GPL-3.0-or-later
-- Bench stand-ins, analysed into each of the two libraries of tb/de25/intv_vhdl.sh: the SDRAM controller with its
-- memory behind it (integers, so four million words fit), and ram_a5.sv's true dual-port RAM.
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY sdram IS
  PORT (
    init       : IN    std_logic;
    clk        : IN    std_logic;
    SDRAM_DQ   : INOUT std_logic_vector(15 DOWNTO 0);
    SDRAM_A    : OUT   std_logic_vector(12 DOWNTO 0);
    SDRAM_DQML : OUT   std_logic;
    SDRAM_DQMH : OUT   std_logic;
    SDRAM_BA   : OUT   std_logic_vector(1 DOWNTO 0);
    SDRAM_nCS  : OUT   std_logic;
    SDRAM_nWE  : OUT   std_logic;
    SDRAM_nRAS : OUT   std_logic;
    SDRAM_nCAS : OUT   std_logic;
    SDRAM_CKE  : OUT   std_logic;
    SDRAM_CLK  : OUT   std_logic;
    wtbt       : IN    std_logic_vector(1 DOWNTO 0);
    addr       : IN    unsigned(24 DOWNTO 0);
    dout       : OUT   std_logic_vector(15 DOWNTO 0);
    din        : IN    std_logic_vector(15 DOWNTO 0);
    wr         : IN    std_logic;
    rd         : IN    std_logic;
    ready      : OUT   std_logic);
END ENTITY sdram;

ARCHITECTURE bench OF sdram IS
  TYPE arr_int IS ARRAY(natural RANGE <>) OF integer RANGE 0 TO 65535;
  SHARED VARIABLE mem : arr_int(0 TO 2**22-1) := (OTHERS => 0);
  SIGNAL cpt : natural RANGE 0 TO 31 := 0;
  SIGNAL sum : natural RANGE 0 TO 65535 := 0;
BEGIN
  -- not data: a sum over every access so far, for the bench to compare
  SDRAM_DQ <= std_logic_vector(to_unsigned(sum, 16));
  SDRAM_A <= (OTHERS => '0');
  SDRAM_BA <= "00";
  (SDRAM_DQML, SDRAM_DQMH, SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CKE, SDRAM_CLK) <=
    std_logic_vector'("00000000");

  PROCESS (clk) IS
    VARIABLE a, w : natural;
  BEGIN
    IF rising_edge(clk) THEN
      -- 6 clocks a read, every eighth access 9 more, as a forced refresh does
      IF cpt > 0 THEN
        cpt <= cpt - 1;
        IF cpt = 1 THEN
          ready <= '1';
        END IF;
      END IF;
      IF init = '1' THEN
        ready <= '0';
        cpt <= 20;
      ELSIF rd = '1' OR wr = '1' THEN
        a := to_integer(addr(22 DOWNTO 1));
        w := mem(a);
        IF wr = '1' THEN
          IF wtbt(0) = '1' THEN
            w := (w / 256) * 256 + to_integer(unsigned(din(7 DOWNTO 0)));
          END IF;
          IF wtbt(1) = '1' THEN
            w := (w MOD 256) + 256 * to_integer(unsigned(din(15 DOWNTO 8)));
          END IF;
          mem(a) := w;
        ELSE
          dout <= std_logic_vector(to_unsigned(w, 16));
        END IF;
        sum <= (sum * 5 + a MOD 65536 + 257 * (a / 65536) + w + to_integer(unsigned(wtbt)) + 7 * boolean'pos(wr = '1')) MOD 65536;
        ready <= '0';
        IF a MOD 8 = 5 THEN
          cpt <= 15;
        ELSE
          cpt <= 6;
        END IF;
      END IF;
    END IF;
  END PROCESS;
END ARCHITECTURE bench;

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY a5_dpram IS
  GENERIC (
    init_file     : string;
    widthad_a     : natural;
    width_a       : natural;
    outdata_reg_a : string;
    outdata_reg_b : string;
    BYTES         : natural);
  PORT (
    address_a : IN  std_logic_vector(widthad_a-1 DOWNTO 0);
    address_b : IN  std_logic_vector(widthad_a-1 DOWNTO 0);
    clock_a   : IN  std_logic;
    clock_b   : IN  std_logic;
    data_a    : IN  std_logic_vector(width_a-1 DOWNTO 0);
    data_b    : IN  std_logic_vector(width_a-1 DOWNTO 0);
    wren_a    : IN  std_logic;
    wren_b    : IN  std_logic;
    byteena_a : IN  std_logic_vector(BYTES-1 DOWNTO 0);
    byteena_b : IN  std_logic_vector(BYTES-1 DOWNTO 0);
    q_a       : OUT std_logic_vector(width_a-1 DOWNTO 0);
    q_b       : OUT std_logic_vector(width_a-1 DOWNTO 0));
END ENTITY a5_dpram;

-- each port reads the new data of its own write, as ram_a5.sv says; byte enables are all on in this core
ARCHITECTURE bench OF a5_dpram IS
  TYPE arr IS ARRAY(natural RANGE <>) OF std_logic_vector(width_a-1 DOWNTO 0);
  SIGNAL mem : arr(0 TO 2**widthad_a-1) := (OTHERS => (OTHERS => '0'));   -- as a block RAM starts
BEGIN
  PROCESS (clock_a) IS
  BEGIN
    IF rising_edge(clock_a) THEN
      q_a <= mem(to_integer(unsigned(address_a)));
      q_b <= mem(to_integer(unsigned(address_b)));
      IF wren_a = '1' THEN
        mem(to_integer(unsigned(address_a))) <= data_a;
        q_a <= data_a;
      END IF;
      IF wren_b = '1' THEN
        mem(to_integer(unsigned(address_b))) <= data_b;
        q_b <= data_b;
      END IF;
    END IF;
  END PROCESS;
END ARCHITECTURE bench;
