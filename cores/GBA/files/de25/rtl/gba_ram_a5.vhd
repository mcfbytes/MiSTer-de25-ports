-- SPDX-License-Identifier: GPL-3.0-or-later
-- gba_ram_a5.vhd -- the GBA core's RAM entities on the DE25-Nano (Agilex 5), in library mem
--
-- rtl/SyncRamDual.vhd, SyncRamDualNotPow2.vhd and SyncRamDualByteEnable.vhd with their names, generics and ports, for
-- de25/files_de25.qip. Upstream's text asks for true dual-port RAMs with old data and for altsyncram, which the family
-- does not have. No instance writes on both ports, which is what these forms rest on: de25/NOTES.md, "Block RAM".

library ieee;
use ieee.std_logic_1164.all;

-- one write port and one read port on one clock; a word read while it is written reads as before the write
entity gba_a5_sdp is
   generic
   (
      WIDTH : natural;
      COUNT : natural
   );
   port
   (
      clk   : in  std_logic;
      we    : in  std_logic;
      waddr : in  natural range 0 to COUNT - 1;
      d     : in  std_logic_vector(WIDTH-1 downto 0);
      re    : in  std_logic;
      raddr : in  natural range 0 to COUNT - 1;
      q     : out std_logic_vector(WIDTH-1 downto 0) := (others => '0')
   );
end entity;

architecture rtl of gba_a5_sdp is
   type memory_t is array(0 to COUNT-1) of std_logic_vector(WIDTH-1 downto 0);
   signal ram : memory_t := (others => (others => '0'));
   attribute ramstyle : string;
   attribute ramstyle of ram : signal is "M20K";
begin

   process(clk)
   begin
      if rising_edge(clk) then
         if (we = '1') then
            ram(waddr) <= d;
         end if;
         if (re = '1') then
            q <= ram(raddr);
         end if;
      end if;
   end process;

end architecture;


library ieee;
use ieee.std_logic_1164.all;

-- both ports read, one of them (either) writes: a copy per reading port, and a copy whose output is open is removed
entity gba_a5_dual is
   generic
   (
      WIDTH : natural;
      COUNT : natural
   );
   port
   (
      clk        : in  std_logic;
      addr_a     : in  natural range 0 to COUNT - 1;
      datain_a   : in  std_logic_vector(WIDTH-1 downto 0);
      dataout_a  : out std_logic_vector(WIDTH-1 downto 0);
      we_a       : in  std_logic;
      re_a       : in  std_logic;
      addr_b     : in  natural range 0 to COUNT - 1;
      datain_b   : in  std_logic_vector(WIDTH-1 downto 0);
      dataout_b  : out std_logic_vector(WIDTH-1 downto 0);
      we_b       : in  std_logic;
      re_b       : in  std_logic
   );
end entity;

architecture rtl of gba_a5_dual is
   signal we    : std_logic;
   signal waddr : natural range 0 to COUNT - 1;
   signal d     : std_logic_vector(WIDTH-1 downto 0);
begin

   -- synthesis translate_off
   assert not (rising_edge(clk) and we_a = '1' and we_b = '1')
      report "gba_a5_dual: both ports write" severity failure;
   -- synthesis translate_on

   we    <= we_a or we_b;
   waddr <= addr_b   when we_b = '1' else addr_a;
   d     <= datain_b when we_b = '1' else datain_a;

   copy_a : entity work.gba_a5_sdp
      generic map (WIDTH => WIDTH, COUNT => COUNT)
      port map (clk => clk, we => we, waddr => waddr, d => d, re => re_a, raddr => addr_a, q => dataout_a);

   copy_b : entity work.gba_a5_sdp
      generic map (WIDTH => WIDTH, COUNT => COUNT)
      port map (clk => clk, we => we, waddr => waddr, d => d, re => re_b, raddr => addr_b, q => dataout_b);

end architecture;


library ieee;
use ieee.std_logic_1164.all;

entity SyncRamDual is
   generic 
   (
      DATA_WIDTH : natural := 8;
      ADDR_WIDTH : natural := 6
   );
   port 
   (
      clk        : in std_logic;
      
      addr_a     : in natural range 0 to 2**ADDR_WIDTH - 1;
      datain_a   : in std_logic_vector((DATA_WIDTH-1) downto 0);
      dataout_a  : out std_logic_vector((DATA_WIDTH -1) downto 0);
      we_a       : in std_logic := '1';
      re_a       : in std_logic := '1';
                 
      addr_b     : in natural range 0 to 2**ADDR_WIDTH - 1;
      datain_b   : in std_logic_vector((DATA_WIDTH-1) downto 0);
      dataout_b  : out std_logic_vector((DATA_WIDTH -1) downto 0);
      we_b       : in std_logic := '1';
      re_b       : in std_logic := '1'
   );
end;

architecture a5 of SyncRamDual is
begin
   ram : entity work.gba_a5_dual
      generic map (WIDTH => DATA_WIDTH, COUNT => 2**ADDR_WIDTH)
      port map (clk => clk,
                addr_a => addr_a, datain_a => datain_a, dataout_a => dataout_a, we_a => we_a, re_a => re_a,
                addr_b => addr_b, datain_b => datain_b, dataout_b => dataout_b, we_b => we_b, re_b => re_b);
end a5;


library ieee;
use ieee.std_logic_1164.all;

entity SyncRamDualNotPow2 is
   generic 
   (
      DATA_WIDTH : natural;
      DATA_COUNT : natural
   );
   port 
   (
      clk        : in std_logic;
      
      addr_a     : in natural range 0 to DATA_COUNT - 1;
      datain_a   : in std_logic_vector((DATA_WIDTH-1) downto 0);
      dataout_a  : out std_logic_vector((DATA_WIDTH -1) downto 0);
      we_a       : in std_logic := '1';
      re_a       : in std_logic := '1';
                 
      addr_b     : in natural range 0 to DATA_COUNT - 1;
      datain_b   : in std_logic_vector((DATA_WIDTH-1) downto 0);
      dataout_b  : out std_logic_vector((DATA_WIDTH -1) downto 0);
      we_b       : in std_logic := '1';
      re_b       : in std_logic := '1'
   );
end;

architecture a5 of SyncRamDualNotPow2 is
begin
   ram : entity work.gba_a5_dual
      generic map (WIDTH => DATA_WIDTH, COUNT => DATA_COUNT)
      port map (clk => clk,
                addr_a => addr_a, datain_a => datain_a, dataout_a => dataout_a, we_a => we_a, re_a => re_a,
                addr_b => addr_b, datain_b => datain_b, dataout_b => dataout_b, we_b => we_b, re_b => re_b);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity SyncRamDualByteEnable is
   generic 
   (
      is_simu     : std_logic;
      is_cyclone5 : std_logic := '0';
      BYTE_WIDTH  : natural := 8;
      ADDR_WIDTH  : natural := 6;
      BYTES       : natural := 4
   );
   port 
   (
      clk        : in std_logic;
      
      addr_a     : in natural range 0 to 2**ADDR_WIDTH - 1;
      datain_a0  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      datain_a1  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      datain_a2  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      datain_a3  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      dataout_a  : out std_logic_vector((BYTES*BYTE_WIDTH-1) downto 0);
      we_a       : in std_logic := '1';
      be_a       : in  std_logic_vector (BYTES - 1 downto 0);
		            
      addr_b     : in natural range 0 to 2**ADDR_WIDTH - 1;
      datain_b0  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      datain_b1  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      datain_b2  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      datain_b3  : in std_logic_vector((BYTE_WIDTH-1) downto 0);
      dataout_b  : out std_logic_vector((BYTES*BYTE_WIDTH-1) downto 0);
      we_b       : in std_logic := '1';
      be_b       : in  std_logic_vector (BYTES - 1 downto 0)
   );
end;

architecture a5 of SyncRamDualByteEnable is

   component gba_a5_vram
      generic (AW : integer; DW : integer);
      port
      (
         clk    : in  std_logic;
         addr_a : in  std_logic_vector(AW-1 downto 0);
         d_a    : in  std_logic_vector(DW-1 downto 0);
         we_a   : in  std_logic;
         q_a    : out std_logic_vector(DW-1 downto 0);
         addr_b : in  std_logic_vector(AW-1 downto 0);
         q_b    : out std_logic_vector(DW-1 downto 0)
      );
   end component;

   signal data_a     : std_logic_vector((4*BYTE_WIDTH-1) downto 0);
   signal we_lane    : std_logic_vector(BYTES-1 downto 0);
   signal addr_a_slv : std_logic_vector(ADDR_WIDTH-1 downto 0);
   signal addr_b_slv : std_logic_vector(ADDR_WIDTH-1 downto 0);

begin

   -- synthesis translate_off
   assert not (rising_edge(clk) and we_b = '1') report "SyncRamDualByteEnable: port B writes" severity failure;
   -- synthesis translate_on

   data_a     <= datain_a3 & datain_a2 & datain_a1 & datain_a0;
   addr_a_slv <= std_logic_vector(to_unsigned(addr_a, ADDR_WIDTH));
   addr_b_slv <= std_logic_vector(to_unsigned(addr_b, ADDR_WIDTH));

   glane : for i in 0 to BYTES-1 generate
   begin
      we_lane(i) <= we_a and be_a(i);

      ram : gba_a5_vram
         generic map (AW => ADDR_WIDTH, DW => BYTE_WIDTH)
         port map (clk => clk,
                   addr_a => addr_a_slv, d_a => data_a(BYTE_WIDTH*(i+1)-1 downto BYTE_WIDTH*i), we_a => we_lane(i),
                   q_a => dataout_a(BYTE_WIDTH*(i+1)-1 downto BYTE_WIDTH*i),
                   addr_b => addr_b_slv, q_b => dataout_b(BYTE_WIDTH*(i+1)-1 downto BYTE_WIDTH*i));
   end generate;

end a5;
