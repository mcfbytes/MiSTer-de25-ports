-- SPDX-License-Identifier: GPL-3.0-or-later
-- The SGB core's RAM entities on Agilex 5 (de25/NOTES.md, "Block RAM"), in place of rtl/bram.vhd and rtl/mlab.vhd.
-- Not de25/rtl/ram_a5.*: its single port is DONT_CARE, its dif refuses unequal widths, its difclk only writes A.

library ieee;
use ieee.std_logic_1164.all;

package sgb_ram_a5_pkg is
	component sgb_a5_sp
		generic (AW : integer; DW : integer; NW : integer);
		port (
			clk  : in  std_logic;
			addr : in  std_logic_vector(AW-1 downto 0);
			d    : in  std_logic_vector(DW-1 downto 0);
			we   : in  std_logic;
			q    : out std_logic_vector(DW-1 downto 0));
	end component;

	component sgb_a5_tdp
		generic (AW : integer; DW : integer; OLD : integer);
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

	component sgb_a5_lanes
		generic (NAW : integer; NDW : integer; WAW : integer; WDW : integer; OLD : integer);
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

	component sgb_a5_mlab
		generic (AW : integer; DW : integer);
		port (
			clk : in  std_logic;
			we  : in  std_logic;
			d   : in  std_logic_vector(DW-1 downto 0);
			wa  : in  std_logic_vector(AW-1 downto 0);
			ra  : in  std_logic_vector(AW-1 downto 0);
			q   : out std_logic_vector(DW-1 downto 0));
	end component;

	component sgb_a5_gate
		generic (AW : integer; DW : integer);
		port (
			clk    : in  std_logic;
			ce_a   : in  std_logic;
			addr_a : in  std_logic_vector(AW-1 downto 0);
			d_a    : in  std_logic_vector(DW-1 downto 0);
			we_a   : in  std_logic;
			q_a    : out std_logic_vector(DW-1 downto 0);
			addr_b : in  std_logic_vector(AW-1 downto 0);
			d_b    : in  std_logic_vector(DW-1 downto 0);
			we_b   : in  std_logic;
			q_b    : out std_logic_vector(DW-1 downto 0));
	end component;
end package;


-- F1 with an init file: one port, new data, contents from a .mif through Quartus's ram_init_file.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sgb_a5_init is
	generic (
		addr_width    : integer;
		data_width    : integer;
		numwords      : integer;
		mem_init_file : string
	);
	port (
		clock   : in  std_logic;
		address : in  std_logic_vector(addr_width-1 downto 0);
		data    : in  std_logic_vector(data_width-1 downto 0);
		wren    : in  std_logic;
		q       : out std_logic_vector(data_width-1 downto 0)
	);
end entity;

architecture a5 of sgb_a5_init is
	type mem_t is array(0 to numwords-1) of std_logic_vector(data_width-1 downto 0);
	signal mem : mem_t;
	attribute ram_init_file : string;
	attribute ram_init_file of mem : signal is mem_init_file;
	signal addr_q : integer range 0 to numwords-1 := 0;
begin
	process(clock)
	begin
		if rising_edge(clock) then
			if wren = '1' then
				mem(to_integer(unsigned(address)) mod numwords) <= data;
			end if;
			addr_q <= to_integer(unsigned(address)) mod numwords;
		end if;
	end process;

	q <= mem(addr_q);
end architecture;


-- spram_sz: F1. `enable` was never connected on the DE10 (clock_enable_input_a BYPASS) and is not here.
library ieee;
use ieee.std_logic_1164.all;
use work.sgb_ram_a5_pkg.all;

entity spram_sz is
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		numwords      : integer := 2**8;
		mem_init_file : string := " ";
		mem_name      : string := "MEM"
	);
	port (
		clock   : in  std_logic;
		address : in  std_logic_vector(addr_width-1 downto 0);
		data    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		enable  : in  std_logic := '1';
		wren    : in  std_logic := '0';
		q       : out std_logic_vector(data_width-1 downto 0);
		cs      : in  std_logic := '1'
	);
end entity;

architecture a5 of spram_sz is
	signal q0 : std_logic_vector(data_width-1 downto 0);
	signal we : std_logic;
begin
	q  <= q0 when cs = '1' else (others => '1');
	we <= wren and cs;

	gPlain : if mem_init_file = " " generate
		ram : sgb_a5_sp
			generic map (AW => addr_width, DW => data_width, NW => numwords)
			port map (clk => clock, addr => address, d => data, we => we, q => q0);
	end generate;

	gInit : if mem_init_file /= " " generate
		ram : entity work.sgb_a5_init
			generic map (addr_width, data_width, numwords, mem_init_file)
			port map (clock => clock, address => address, data => data, wren => we, q => q0);
	end generate;
end architecture;


library ieee;
use ieee.std_logic_1164.all;

entity spram is
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " ";
		mem_name      : string := "MEM"
	);
	port (
		clock   : in  std_logic;
		address : in  std_logic_vector(addr_width-1 downto 0);
		data    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		enable  : in  std_logic := '1';
		wren    : in  std_logic := '0';
		q       : out std_logic_vector(data_width-1 downto 0);
		cs      : in  std_logic := '1'
	);
end entity;

architecture a5 of spram is
begin
	spram_sz : entity work.spram_sz
	generic map(addr_width, data_width, 2**addr_width, mem_init_file, mem_name)
	port map(clock, address, data, enable, wren, q, cs);
end architecture;


-- dpram_dif: F2 for equal widths, F3/F4 (lanes) otherwise; OLD by shape (old_for).
-- enable_a/enable_b (clock enables on the DE10) are not connected: no site drives them.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The Game Boy's boot ROM: 256 bytes from a .mif, read by port A; a 16-bit write of port B lands low byte, high byte.
entity sgb_a5_boot is
	generic (mem_init_file : string);
	port (
		clock     : in  std_logic;
		address_a : in  std_logic_vector(7 downto 0);
		q_a       : out std_logic_vector(7 downto 0);
		address_b : in  std_logic_vector(6 downto 0);
		data_b    : in  std_logic_vector(15 downto 0);
		wren_b    : in  std_logic
	);
end entity;

architecture a5 of sgb_a5_boot is
	type mem_t is array(0 to 255) of std_logic_vector(7 downto 0);
	signal mem : mem_t;
	attribute ram_init_file : string;
	attribute ram_init_file of mem : signal is mem_init_file;
	signal hi_we  : std_logic := '0';
	signal hi_a   : std_logic_vector(6 downto 0) := (others => '0');
	signal hi_d   : std_logic_vector(7 downto 0) := (others => '0');
	signal wad    : std_logic_vector(7 downto 0);
	signal wda    : std_logic_vector(7 downto 0);
	signal we     : std_logic;
begin
	wad <= hi_a & '1' when hi_we = '1' else address_b & '0';
	wda <= hi_d when hi_we = '1' else data_b(7 downto 0);
	we  <= wren_b or hi_we;

	process(clock)
	begin
		if rising_edge(clock) then
			hi_we <= wren_b and not hi_we;
			hi_a  <= address_b;
			hi_d  <= data_b(15 downto 8);
			if we = '1' then
				mem(to_integer(unsigned(wad))) <= wda;
			end if;
			q_a <= mem(to_integer(unsigned(address_a)));
		end if;
	end process;
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.sgb_ram_a5_pkg.all;

entity dpram_dif is
	generic (
		addr_width_a  : integer := 8;
		data_width_a  : integer := 8;
		addr_width_b  : integer := 8;
		data_width_b  : integer := 8;
		mem_init_file : string := " "
	);
	port (
		clock     : in  std_logic;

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

architecture a5 of dpram_dif is
	-- old data on the cross-port read where the core can reach it (de25/NOTES.md, "Block RAM")
	function old_for(awa, dwa, awb, dwb : integer) return integer is
	begin
		if awa = 7 and dwa = 8 and awb = 7 and dwb = 8 then return 1; end if;      -- DSP REGRAM, Game Boy OAM
		if awa = 7 and dwa = 16 and awb = 7 and dwb = 16 then return 1; end if;    -- DSP BRR_BUF
		if awa = 16 and dwa = 8 and awb = 16 and dwb = 8 then return 1; end if;    -- cartridge RAM
		if awa = 11 and dwa = 8 and awb = 10 and dwb = 16 then return 1; end if;   -- ICD2 tile buffers
		if awa = 8 and dwa = 16 and awb = 7 and dwb = 32 then return 1; end if;    -- PPU OAM
		return 0;
	end function;
	constant OLD : integer := old_for(addr_width_a, data_width_a, addr_width_b, data_width_b);

	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
	signal we_a, we_b : std_logic;
begin
	q_a  <= q0 when cs_a = '1' else (others => '1');
	q_b  <= q1 when cs_b = '1' else (others => '1');
	we_a <= wren_a and cs_a;
	we_b <= wren_b and cs_b;

	assert mem_init_file = " " or (addr_width_a = 8 and data_width_a = 8 and addr_width_b = 7 and data_width_b = 16)
		report "dpram_dif: no form for an init file in this shape" severity failure;

	gBoot : if mem_init_file /= " " generate
		ram : entity work.sgb_a5_boot
			generic map (mem_init_file)
			port map (clock => clock, address_a => address_a, q_a => q0,
			          address_b => address_b, data_b => data_b, wren_b => we_b);
		q1 <= (others => '0');
	end generate;

	gEq : if mem_init_file = " " and data_width_a = data_width_b generate
		ram : sgb_a5_tdp
			generic map (AW => addr_width_a, DW => data_width_a, OLD => OLD)
			port map (clk => clock,
			          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;

	gLanes : if mem_init_file = " " and data_width_a < data_width_b generate
		ram : sgb_a5_lanes
			generic map (NAW => addr_width_a, NDW => data_width_a, WAW => addr_width_b, WDW => data_width_b, OLD => OLD)
			port map (clk => clock,
			          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;

	assert data_width_a <= data_width_b report "dpram_dif: a wide port A has no form here" severity failure;
end architecture;


-- dpram: dpram_dif (F2), or with an init file two F1 ROMs (F5: no site writes one).
library ieee;
use ieee.std_logic_1164.all;

entity dpram is
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " "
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
begin
	gRam : if mem_init_file = " " generate
		ram : entity work.dpram_dif
			generic map(addr_width, data_width, addr_width, data_width, mem_init_file)
			port map(clock, address_a, data_a, enable_a, wren_a, q_a, cs_a,
			         address_b, data_b, enable_b, wren_b, q_b, cs_b);
	end generate;

	gRom : if mem_init_file /= " " generate
		rom_a : entity work.spram_sz
			generic map(addr_width, data_width, 2**addr_width, mem_init_file, "MEM")
			port map(clock => clock, address => address_a, data => data_a, wren => wren_a, q => q_a, cs => cs_a);
		rom_b : entity work.spram_sz
			generic map(addr_width, data_width, 2**addr_width, mem_init_file, "MEM")
			port map(clock => clock, address => address_b, data => data_b, wren => wren_b, q => q_b, cs => cs_b);
	end generate;
end architecture;


-- dpram_difclk: the Game Boy's work, video and high RAM (sgb_a5_gate).
library ieee;
use ieee.std_logic_1164.all;
use work.sgb_ram_a5_pkg.all;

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
	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
	signal we_a, we_b : std_logic;
begin
	q_a  <= q0 when cs_a = '1' else (others => '1');
	q_b  <= q1 when cs_b = '1' else (others => '1');
	we_a <= wren_a and cs_a;
	we_b <= wren_b and cs_b;

	assert addr_width_a = addr_width_b and data_width_a = data_width_b and mem_init_file = " "
		report "dpram_difclk: no DE25 form for this shape" severity failure;

	-- one clock: the core drives clock0 with clock1's (rtl/chip/SGB/GB/gb.v under MISTER_DE25), enable_a is its gate
	ram : sgb_a5_gate
		generic map (AW => addr_width_a, DW => data_width_a)
		port map (clk => clock1, ce_a => enable_a,
		          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
		          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.sgb_ram_a5_pkg.all;

entity mlab is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock     : in  std_logic;
		rdaddress : in  std_logic_vector(addr_width-1 downto 0);
		wraddress : in  std_logic_vector(addr_width-1 downto 0);
		data      : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		wren      : in  std_logic := '0';
		q         : out std_logic_vector(data_width-1 downto 0);
		cs        : in  std_logic := '1'
	);
end entity;

architecture a5 of mlab is
	signal q0 : std_logic_vector(data_width-1 downto 0);
begin
	-- as rtl/mlab.vhd: cs masks q only, the write is not gated by it
	q <= q0 when cs = '1' else (others => '1');

	ram : sgb_a5_mlab
		generic map (AW => addr_width, DW => data_width)
		port map (clk => clock, we => wren, d => data, wa => wraddress, ra => rdaddress, q => q0);
end architecture;
