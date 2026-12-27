-- SPDX-License-Identifier: GPL-3.0-or-later
-- The TurboGrafx-16 core's RAM entities on Agilex 5, in place of rtl/dpram.vhd (same names, generics and ports).
-- Not de25/rtl/ram_a5.*: this core's dpram has other generics and port names (de25/NOTES.md, "Block RAM").

library ieee;
use ieee.std_logic_1164.all;

package tgfx_ram_a5_pkg is
	component tgfx_a5_tdp
		generic (AW : integer; DW : integer);
		port (
			clk    : in  std_logic;
			addr_a : in  std_logic_vector(AW-1 downto 0);
			d_a    : in  std_logic_vector(DW-1 downto 0);
			we_a   : in  std_logic;
			q_a    : out std_logic_vector(DW-1 downto 0);
			addr_b : in  std_logic_vector(AW-1 downto 0);
			d_b    : in  std_logic_vector(DW-1 downto 0);
			we_b   : in  std_logic;
			q_b    : out std_logic_vector(DW-1 downto 0));
	end component;

	component tgfx_a5_lanes
		generic (NAW : integer; NDW : integer; WAW : integer; WDW : integer);
		port (
			clk    : in  std_logic;
			addr_a : in  std_logic_vector(NAW-1 downto 0);
			d_a    : in  std_logic_vector(NDW-1 downto 0);
			we_a   : in  std_logic;
			q_a    : out std_logic_vector(NDW-1 downto 0);
			addr_b : in  std_logic_vector(WAW-1 downto 0);
			d_b    : in  std_logic_vector(WDW-1 downto 0);
			we_b   : in  std_logic;
			q_b    : out std_logic_vector(WDW-1 downto 0));
	end component;

	component tgfx_a5_pack
		generic (NAW : integer; NDW : integer; WAW : integer; WDW : integer);
		port (
			clk  : in  std_logic;
			addr : in  std_logic_vector(NAW-1 downto 0);
			d    : in  std_logic_vector(NDW-1 downto 0);
			we   : in  std_logic;
			q    : out std_logic_vector(NDW-1 downto 0));
	end component;

	component tgfx_a5_bit
		generic (WAW : integer);
		port (
			clk    : in  std_logic;
			addr_a : in  std_logic_vector(WAW+3 downto 0);
			d_a    : in  std_logic;
			we_a   : in  std_logic;
			q_a    : out std_logic;
			addr_b : in  std_logic_vector(WAW-1 downto 0);
			d_b    : in  std_logic_vector(15 downto 0);
			we_b   : in  std_logic;
			q_b    : out std_logic_vector(15 downto 0));
	end component;
end package;


-- Contents from a .mif (its path from the project directory). Port A reads and writes with new data on a write;
-- port B reads a second copy, the old word when A writes it in that clock (the DE10: don't care).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tgfx_a5_init is
	generic (
		addr_width    : integer;
		data_width    : integer;
		mem_init_file : string
	);
	port (
		clock     : in  std_logic;
		address_a : in  std_logic_vector(addr_width-1 downto 0);
		data_a    : in  std_logic_vector(data_width-1 downto 0);
		wren_a    : in  std_logic;
		q_a       : out std_logic_vector(data_width-1 downto 0);
		address_b : in  std_logic_vector(addr_width-1 downto 0);
		q_b       : out std_logic_vector(data_width-1 downto 0)
	);
end entity;

architecture a5 of tgfx_a5_init is
	type mem_t is array(0 to 2**addr_width-1) of std_logic_vector(data_width-1 downto 0);
	signal mem_a : mem_t;
	signal mem_b : mem_t;
	attribute ram_init_file : string;
	attribute ram_init_file of mem_a : signal is mem_init_file;
	attribute ram_init_file of mem_b : signal is mem_init_file;
	signal addr_q : integer range 0 to 2**addr_width-1 := 0;
begin
	process(clock)
	begin
		if rising_edge(clock) then
			if wren_a = '1' then
				mem_a(to_integer(unsigned(address_a))) <= data_a;
			end if;
			addr_q <= to_integer(unsigned(address_a));
		end if;
	end process;

	q_a <= mem_a(addr_q);

	process(clock)
	begin
		if rising_edge(clock) then
			if wren_a = '1' then
				mem_b(to_integer(unsigned(address_a))) <= data_a;
			end if;
			q_b <= mem_b(to_integer(unsigned(address_b)));
		end if;
	end process;
end architecture;


-- dpram, by shape: a .mif (tgfx_a5_init), the 128K x 4 ADPCM RAM (packed two to a byte), or two plain ports.
-- enable_a and enable_b (clock enables on the DE10) are not connected: no site drives them.
library ieee;
use ieee.std_logic_1164.all;
use work.tgfx_ram_a5_pkg.all;

entity dpram is
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " ";
		disable_value : std_logic := '1'
	);
	port (
		clock     : in  std_logic;
		address_a : in  std_logic_vector(addr_width-1 downto 0);
		data_a    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		enable_a  : in  std_logic := '1';
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width-1 downto 0);
		cs_a      : in  std_logic := '1';

		address_b : in  std_logic_vector(addr_width-1 downto 0) := (others => '0');
		data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		enable_b  : in  std_logic := '1';
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width-1 downto 0);
		cs_b      : in  std_logic := '1'
	);
end entity;

architecture a5 of dpram is
	constant VOLTAB  : boolean := mem_init_file = "HUC6280/voltab.mif";
	constant PALETTE : boolean := mem_init_file = "huc6260_palette_init.mif";
	constant PLAIN   : boolean := mem_init_file = " ";
	constant ADPCM   : boolean := PLAIN and addr_width = 17 and data_width = 4;
	signal q0, q1    : std_logic_vector(data_width-1 downto 0);
	signal we_a, we_b : std_logic;
begin
	q_a  <= q0 when cs_a = '1' else (others => disable_value);
	q_b  <= q1 when cs_b = '1' else (others => disable_value);
	we_a <= wren_a and cs_a;
	we_b <= wren_b and cs_b;

	assert PLAIN or VOLTAB or PALETTE report "dpram: this .mif has no DE25 path here" severity failure;

	-- Quartus 17 finds a .mif beside rtl/dpram.vhd; Quartus Prime Pro gets its path from the project directory
	gVol : if VOLTAB generate
		ram : entity work.tgfx_a5_init
			generic map (addr_width, data_width, "rtl/HUC6280/voltab.mif")
			port map (clock, address_a, data_a, we_a, q0, address_b, q1);
	end generate;

	gPal : if PALETTE generate
		ram : entity work.tgfx_a5_init
			generic map (addr_width, data_width, "rtl/huc6260_palette_init.mif")
			port map (clock, address_a, data_a, we_a, q0, address_b, q1);
	end generate;

	-- the ADPCM RAM's port B is not used
	gAdpcm : if ADPCM generate
		ram : tgfx_a5_pack
			generic map (NAW => addr_width, NDW => data_width, WAW => addr_width-1, WDW => 2*data_width)
			port map (clk => clock, addr => address_a, d => data_a, we => we_a, q => q0);
		q1 <= (others => '0');
	end generate;

	gTdp : if PLAIN and not ADPCM generate
		ram : tgfx_a5_tdp
			generic map (AW => addr_width, DW => data_width)
			port map (clk => clock,
			          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;
end architecture;


-- dpram_difclk: both sites clock both ports with clk_sys, so clock1 is not used. The backup RAM (2K x 8, 1K x 16)
-- is byte lanes; the MB128 RAM (1M x 1, 64K x 16) is tgfx_a5_bit.
library ieee;
use ieee.std_logic_1164.all;
use work.tgfx_ram_a5_pkg.all;

entity dpram_difclk is
	generic (
		addr_width_a  : integer := 8;
		data_width_a  : integer := 8;
		addr_width_b  : integer := 8;
		data_width_b  : integer := 8;
		mem_init_file : string := " "
	);
	port (
		clock0    : in  std_logic;
		clock1    : in  std_logic;

		address_a : in  std_logic_vector(addr_width_a-1 downto 0);
		data_a    : in  std_logic_vector(data_width_a-1 downto 0) := (others => '0');
		enable_a  : in  std_logic := '1';
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width_a-1 downto 0);
		cs_a      : in  std_logic := '1';

		address_b : in  std_logic_vector(addr_width_b-1 downto 0) := (others => '0');
		data_b    : in  std_logic_vector(data_width_b-1 downto 0) := (others => '0');
		enable_b  : in  std_logic := '1';
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width_b-1 downto 0);
		cs_b      : in  std_logic := '1'
	);
end entity;

architecture a5 of dpram_difclk is
	constant BRAM  : boolean := data_width_a = 8 and data_width_b = 16 and addr_width_a = addr_width_b + 1;
	constant MB128 : boolean := data_width_a = 1 and data_width_b = 16 and addr_width_a = addr_width_b + 4;
	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
	signal we_a, we_b : std_logic;
begin
	q_a  <= q0 when cs_a = '1' else (others => '1');
	q_b  <= q1 when cs_b = '1' else (others => '1');
	we_a <= wren_a and cs_a;
	we_b <= wren_b and cs_b;

	assert BRAM or MB128 report "dpram_difclk: no DE25 form for this shape" severity failure;

	gBram : if BRAM generate
		ram : tgfx_a5_lanes
			generic map (NAW => addr_width_a, NDW => data_width_a, WAW => addr_width_b, WDW => data_width_b)
			port map (clk => clock0,
			          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;

	gMb : if MB128 generate
		ram : tgfx_a5_bit
			generic map (WAW => addr_width_b)
			port map (clk => clock0,
			          addr_a => address_a, d_a => data_a(0), we_a => we_a, q_a => q0(0),
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;
end architecture;


-- The final palette (palette.mif, 512 colours to RGB888): TurboGrafx16.sv's palette_ram, read only.
library ieee;
use ieee.std_logic_1164.all;

entity tgfx_palette_rom is
	port (
		clock   : in  std_logic;
		address : in  std_logic_vector(8 downto 0);
		q       : out std_logic_vector(23 downto 0)
	);
end entity;

architecture a5 of tgfx_palette_rom is
begin
	rom : entity work.tgfx_a5_init
		generic map (9, 24, "palette.mif")
		port map (clock => clock, address_a => address, data_a => (others => '0'), wren_a => '0', q_a => q,
		          address_b => (others => '0'), q_b => open);
end architecture;
