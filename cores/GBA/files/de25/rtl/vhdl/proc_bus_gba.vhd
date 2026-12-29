-- DE25-Nano copy of rtl/proc_bus_gba.vhd, written by de25/rtl/vhdl/gen.py: do not edit it here.
-----------------------------------------------------------------
--------------- Proc Bus Package --------------------------------
-----------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

package pProc_bus_gba is

   constant proc_buswidth : integer := 32;
   constant proc_busadr   : integer := 28;

   constant proc_buscount : integer := 1;

   constant ACCESS_8BIT  : std_logic_vector(1 downto 0) := "00";
   constant ACCESS_16BIT : std_logic_vector(1 downto 0) := "01";
   constant ACCESS_32BIT : std_logic_vector(1 downto 0) := "10";

   type proc_bus_gb_type is record
      Din  : std_logic_vector(proc_buswidth-1 downto 0);
      Adr  : std_logic_vector(proc_busadr-1 downto 0);
      rnw  : std_logic;
      ena  : std_logic;
      acc  : std_logic_vector(1 downto 0);
      bEna : std_logic_vector(3 downto 0);
      rst  : std_logic;
   end record;

   -- what a register drives back; done: a part of this word can be read. Nobody answers: the CPU gets the open bus
   type proc_bus_ret_type is record
      Dout : std_logic_vector(proc_buswidth-1 downto 0);
      done : std_logic;
   end record;
   constant PROC_BUS_RET_NONE : proc_bus_ret_type := ((others => '0'), '0');
   type proc_bus_ret_array is array(natural range <>) of proc_bus_ret_type;
   function wired_or(r : proc_bus_ret_array) return proc_bus_ret_type;

end package;

package body pProc_bus_gba is
   function wired_or(r : proc_bus_ret_array) return proc_bus_ret_type is
      variable v : proc_bus_ret_type := PROC_BUS_RET_NONE;
   begin
      for i in r'range loop
         v.Dout := v.Dout or r(i).Dout;
         v.done := v.done or r(i).done;
      end loop;
      return v;
   end function;
end package body;


-----------------------------------------------------------------
--------------- Reg Map Package --------------------------------
-----------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

library work;
use work.pProc_bus_gba.all;

package pRegmap_gba is

   type regaccess_type is
   (
      readwrite,
      readonly,
      writeonly,
      writeDone -- writeonly, but does send back done, so it is not dead
   );

   type regmap_type is record
      Adr         : integer range 0 to (2**proc_busadr)-1;
      upper       : integer range 0 to proc_buswidth-1;
      lower       : integer range 0 to proc_buswidth-1;
      size        : integer range 0 to (2**proc_busadr)-1;
      startval    : integer;
      acccesstype : regaccess_type;
   end record;

end package;

-----------------------------------------------------------------
--------------- Reg Interface -----------------------------------
-----------------------------------------------------------------


library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

library work;
use work.pProc_bus_gba.all;
use work.pRegmap_gba.all;

entity eProcReg_gba  is
   generic
   (
      Reg       : regmap_type;
      index     : integer := 0
   );
   port
   (
      clk       : in    std_logic;
      proc_bus  : in    proc_bus_gb_type;
      proc_ret  : out   proc_bus_ret_type;
      Din       : in    std_logic_vector(Reg.upper downto Reg.lower);
      Dout      : out   std_logic_vector(Reg.upper downto Reg.lower);
      written   : out   std_logic := '0';
      bEna      : out   std_logic_vector(3 downto 0) := "0000"
   );
end entity;

architecture arch of eProcReg_gba is

   signal Dout_buffer : std_logic_vector(Reg.upper downto Reg.lower) := std_logic_vector(to_unsigned(Reg.startval,Reg.upper-Reg.lower+1));

   signal Adr : std_logic_vector(proc_bus.adr'left downto 0);

begin

   Adr <= std_logic_vector(to_unsigned(Reg.Adr + index, proc_bus.adr'length));

   greadwrite : if (Reg.acccesstype = readwrite or Reg.acccesstype = writeonly or Reg.acccesstype = writeDone) generate
   begin

      process (clk)
      begin
         if rising_edge(clk) then

            written <= '0';
            bEna <= "0000";

            if (proc_bus.rst = '1') then

               Dout_buffer <= std_logic_vector(to_unsigned(Reg.startval,Reg.upper-Reg.lower+1));

            else

               if (proc_bus.Adr = Adr and proc_bus.rnw = '0' and proc_bus.ena = '1') then
                  for i in Reg.lower to Reg.upper loop
                     if ((proc_bus.bEna(0) = '1' and i < 8) or
                     (proc_bus.bEna(1) = '1' and i >= 8 and i < 16) or
                     (proc_bus.bEna(2) = '1' and i >= 16 and i < 24) or
                     (proc_bus.bEna(3) = '1' and i >= 24)) then
                        Dout_buffer(i) <= proc_bus.Din(i);
                        written        <= '1';
                        bEna           <= proc_bus.bEna;
                     end if;
                  end loop;
               end if;

            end if;

         end if;
      end process;
   end generate;

   Dout <= Dout_buffer;

   process (proc_bus.Adr, Adr, Din)
   begin
      proc_ret <= PROC_BUS_RET_NONE;
      if (proc_bus.Adr = Adr) then
         if (Reg.acccesstype = readwrite or Reg.acccesstype = readonly) then
            proc_ret.Dout(Reg.upper downto Reg.lower) <= Din;
         end if;
         if (Reg.acccesstype /= writeonly) then
            proc_ret.done <= '1';
         end if;
      end if;
   end process;

end architecture;
