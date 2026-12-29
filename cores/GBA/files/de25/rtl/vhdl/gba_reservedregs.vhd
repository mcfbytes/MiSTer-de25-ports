-- DE25-Nano copy of rtl/gba_reservedregs.vhd, written by de25/rtl/vhdl/gen.py: do not edit it here.
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

use work.pProc_bus_gba.all;

entity gba_reservedregs is
   port
   (
      clk100  : in    std_logic;
      gb_bus  : in    proc_bus_gb_type;
      gb_ret  : out   proc_bus_ret_type
   );
end entity;

architecture arch of gba_reservedregs is


begin


   gb_ret <= PROC_BUS_RET_NONE;

end architecture;
