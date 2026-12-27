-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/dpram_1r1w.vhd and rtl/sprom.vhd for the DE25-Nano: the same entities and ports, inferred (altsyncram is a
-- Cyclone V function). Written by tb/de25/coco_vhdl.py, which also checks this file.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One write port, one read port, data one clock after the address. A read of the byte being written is undefined, as
-- in the original (DONT_CARE); a write past the last word is dropped.
entity dpram_1r1w is
  generic
  (
    numwords_a  : natural;
    widthad_a   : natural;
    width_a     : natural := 8
  );
  port
  (
    data        : in std_logic_vector(width_a-1 downto 0);
    rdaddress   : in std_logic_vector(widthad_a-1 downto 0);
    rdclock     : in std_logic;
    rdclocken   : in std_logic := '1';
    wraddress   : in std_logic_vector(widthad_a-1 downto 0);
    wrclock     : in std_logic;
    wrclocken   : in std_logic := '1';
    wren        : in std_logic := '1';
    q           : out std_logic_vector(width_a-1 downto 0)
  );
end dpram_1r1w;

architecture a5 of dpram_1r1w is
  type mem_t is array (0 to numwords_a-1) of std_logic_vector(width_a-1 downto 0);
  signal mem : mem_t := (others => (others => '0'));
  attribute ramstyle : string;
  attribute ramstyle of mem : signal is "M20K, no_rw_check";
begin
  process (wrclock)
  begin
    if rising_edge(wrclock) then
      if wrclocken = '1' and wren = '1' and unsigned(wraddress) < numwords_a then
        mem(to_integer(unsigned(wraddress))) <= data;
      end if;
    end if;
  end process;

  process (rdclock)
  begin
    if rising_edge(rdclock) then
      if rdclocken = '1' then
        q <= mem(to_integer(unsigned(rdaddress)));
      end if;
    end if;
  end process;
end a5;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The VDG's character ROM, this core's only sprom. The contents are here, from rtl/mc6847_ntsc.hex, so that no file
-- can go missing without an error; init_file is not read. The upper half is empty, as in the original.
entity sprom is
  generic
  (
    init_file   : string := "";
    widthad_a   : natural;
    width_a     : natural := 8
  );
  port
  (
    address     : in std_logic_vector(widthad_a-1 downto 0);
    clock       : in std_logic;
    q           : out std_logic_vector(width_a-1 downto 0)
  );
end sprom;

architecture a5 of sprom is
  type rom_t is array (0 to 2047) of std_logic_vector(7 downto 0);
  constant rom : rom_t := (
    x"00", x"00", x"00", x"1C", x"22", x"02", x"1A", x"2A", x"2A", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"14", x"22", x"22", x"3E", x"22", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3C", x"12", x"12", x"1C", x"12", x"12", x"3C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"20", x"20", x"20", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3C", x"12", x"12", x"12", x"12", x"12", x"3C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"20", x"20", x"38", x"20", x"20", x"3E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"20", x"20", x"38", x"20", x"20", x"20", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1E", x"20", x"20", x"26", x"22", x"22", x"1E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"22", x"22", x"3E", x"22", x"22", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"08", x"08", x"08", x"08", x"08", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"02", x"02", x"02", x"02", x"22", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"24", x"28", x"30", x"28", x"24", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"20", x"20", x"20", x"20", x"20", x"20", x"3E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"36", x"2A", x"2A", x"22", x"22", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"32", x"2A", x"26", x"22", x"22", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"22", x"22", x"22", x"22", x"22", x"3E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3C", x"22", x"22", x"3C", x"20", x"20", x"20", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"22", x"22", x"2A", x"24", x"1A", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3C", x"22", x"22", x"3C", x"28", x"24", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"10", x"08", x"04", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"08", x"08", x"08", x"08", x"08", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"22", x"22", x"22", x"22", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"22", x"22", x"14", x"14", x"08", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"22", x"22", x"2A", x"2A", x"36", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"22", x"14", x"08", x"14", x"22", x"22", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"22", x"22", x"14", x"08", x"08", x"08", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"02", x"04", x"08", x"10", x"20", x"3E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"38", x"20", x"20", x"20", x"20", x"20", x"38", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"20", x"20", x"10", x"08", x"04", x"02", x"02", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"0E", x"02", x"02", x"02", x"02", x"02", x"0E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"1C", x"2A", x"08", x"08", x"08", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"08", x"10", x"3E", x"10", x"08", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"08", x"08", x"08", x"08", x"00", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"14", x"14", x"14", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"14", x"14", x"36", x"00", x"36", x"14", x"14", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"1E", x"20", x"1C", x"02", x"3C", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"32", x"32", x"04", x"08", x"10", x"26", x"26", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"10", x"28", x"28", x"10", x"2A", x"24", x"1A", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"18", x"18", x"18", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"10", x"20", x"20", x"20", x"10", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"04", x"02", x"02", x"02", x"04", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"08", x"1C", x"3E", x"1C", x"08", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"08", x"08", x"3E", x"08", x"08", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"00", x"00", x"30", x"30", x"10", x"20", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"00", x"00", x"3E", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"30", x"30", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"02", x"02", x"04", x"08", x"10", x"20", x"20", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"18", x"24", x"24", x"24", x"24", x"24", x"18", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"08", x"18", x"08", x"08", x"08", x"08", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"02", x"1C", x"20", x"20", x"3E", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"02", x"0C", x"02", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"04", x"0C", x"14", x"3E", x"04", x"04", x"04", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"20", x"3C", x"02", x"02", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"20", x"20", x"3C", x"22", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"3E", x"02", x"04", x"08", x"10", x"20", x"20", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"22", x"1C", x"22", x"22", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"1C", x"22", x"22", x"1E", x"02", x"02", x"1C", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"18", x"18", x"00", x"18", x"18", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"18", x"18", x"00", x"18", x"18", x"08", x"10", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"04", x"08", x"10", x"20", x"10", x"08", x"04", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"00", x"00", x"3E", x"00", x"3E", x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"10", x"08", x"04", x"02", x"04", x"08", x"10", x"00", x"00", x"00", x"00", x"00", x"00",
    x"00", x"00", x"00", x"18", x"24", x"04", x"08", x"08", x"00", x"08", x"00", x"00", x"00", x"00", x"00", x"00",
    others => x"00");
begin
  process (clock)
  begin
    if rising_edge(clock) then
      q <= rom(to_integer(unsigned(address)));
    end if;
  end process;
end a5;
