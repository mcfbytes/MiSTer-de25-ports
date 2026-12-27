-- SPDX-License-Identifier: GPL-3.0-or-later
-- Bench model of de25/rtl/ram_a5.vhd's dpram as this core uses it (a5_tdp): one clock, each port reads its own new
-- data, a read of the word the other port writes is X. The other entities and options of that file are not here.
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY dpram IS
  GENERIC (
    widthad_a : natural;
    width_a   : natural := 8);
  PORT (
    address_a : IN  std_logic_vector(widthad_a-1 DOWNTO 0);
    address_b : IN  std_logic_vector(widthad_a-1 DOWNTO 0) := (OTHERS => '0');
    clock_a   : IN  std_logic;
    clock_b   : IN  std_logic;
    data_a    : IN  std_logic_vector(width_a-1 DOWNTO 0) := (OTHERS => '0');
    data_b    : IN  std_logic_vector(width_a-1 DOWNTO 0) := (OTHERS => '0');
    wren_a    : IN  std_logic := '0';
    wren_b    : IN  std_logic := '0';
    q_a       : OUT std_logic_vector(width_a-1 DOWNTO 0);
    q_b       : OUT std_logic_vector(width_a-1 DOWNTO 0));
END ENTITY dpram;

ARCHITECTURE model OF dpram IS
  TYPE arr IS ARRAY(natural RANGE <>) OF std_logic_vector(width_a-1 DOWNTO 0);
  SHARED VARIABLE mem : arr(0 TO 2**widthad_a-1) := (OTHERS => (OTHERS => '0'));
BEGIN
  PROCESS(clock_a) IS
  BEGIN
    IF rising_edge(clock_a) THEN
      IF wren_a='1' THEN
        mem(to_integer(unsigned(address_a))):=data_a;
      END IF;
      IF wren_b='1' AND address_a=address_b THEN
        q_a<=(OTHERS => 'X');
      ELSE
        q_a<=mem(to_integer(unsigned(address_a)));
      END IF;
    END IF;
  END PROCESS;

  PROCESS(clock_a) IS
  BEGIN
    IF rising_edge(clock_a) THEN
      IF wren_b='1' THEN
        mem(to_integer(unsigned(address_b))):=data_b;
      END IF;
      IF wren_a='1' AND address_a=address_b THEN
        q_b<=(OTHERS => 'X');
      ELSE
        q_b<=mem(to_integer(unsigned(address_b)));
      END IF;
    END IF;
  END PROCESS;
END ARCHITECTURE model;
