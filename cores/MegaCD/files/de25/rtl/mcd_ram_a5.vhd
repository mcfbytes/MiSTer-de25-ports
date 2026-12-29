-- SPDX-License-Identifier: GPL-3.0-or-later
-- The Mega CD core's RAM entities on Agilex 5, in place of rtl/bram.vhd (altsyncram): the same names, generics,
-- ports and defaults. Cross-port reads return the old word (de25/NOTES.md, "Block RAM").

library ieee;
use ieee.std_logic_1164.all;

package mcd_ram_a5_pkg is
	component mcd_a5_sp
		generic (AW : integer; DW : integer);
		port (
			clk  : in  std_logic;
			addr : in  std_logic_vector(AW-1 downto 0);
			d    : in  std_logic_vector(DW-1 downto 0);
			we   : in  std_logic;
			q    : out std_logic_vector(DW-1 downto 0));
	end component;

	component mcd_a5_tdp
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

	component mcd_a5_lanes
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
end package;


-- one port, new data on a write; `enable` was never connected on the DE10 (clock_enable_input_a BYPASS)
library ieee;
use ieee.std_logic_1164.all;
use work.mcd_ram_a5_pkg.all;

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
	signal q0 : std_logic_vector(data_width-1 downto 0);
	signal we : std_logic;
begin
	assert mem_init_file = " " report "spram: no init file on Agilex 5 here" severity failure;
	q  <= q0 when cs = '1' else (others => '1');
	we <= wren and cs;

	ram : mcd_a5_sp
		generic map (AW => addr_width, DW => data_width)
		port map (clk => clock, addr => address, d => data, we => we, q => q0);
end architecture;


-- two ports; enable_a and enable_b (clock enables on the DE10) are not built: no instance drives them
library ieee;
use ieee.std_logic_1164.all;
use work.mcd_ram_a5_pkg.all;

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
	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
	signal we_a, we_b : std_logic;
begin
	assert mem_init_file = " " report "dpram_dif: no init file on Agilex 5 here" severity failure;
	assert data_width_a <= data_width_b report "dpram_dif: a wide port A has no form here" severity failure;

	q_a  <= q0 when cs_a = '1' else (others => '1');
	q_b  <= q1 when cs_b = '1' else (others => '1');
	we_a <= wren_a and cs_a;
	we_b <= wren_b and cs_b;

	gEq : if data_width_a = data_width_b generate
		ram : mcd_a5_tdp
			generic map (AW => addr_width_a, DW => data_width_a)
			port map (clk => clock,
			          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;

	gLanes : if data_width_a < data_width_b generate
		ram : mcd_a5_lanes
			generic map (NAW => addr_width_a, NDW => data_width_a, WAW => addr_width_b, WDW => data_width_b)
			port map (clk => clock,
			          addr_a => address_a, d_a => data_a, we_a => we_a, q_a => q0,
			          addr_b => address_b, d_b => data_b, we_b => we_b, q_b => q1);
	end generate;
end architecture;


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
	ram : entity work.dpram_dif
		generic map(addr_width, data_width, addr_width, data_width, mem_init_file)
		port map(clock, address_a, data_a, enable_a, wren_a, q_a, cs_a,
		         address_b, data_b, enable_b, wren_b, q_b, cs_b);
end architecture;


-- the VDP's two-port RAM
library ieee;
use ieee.std_logic_1164.all;

entity DualPortRAM is
	generic (
		addrbits : integer := 8;
		databits : integer := 8
	);
	port (
		clock     : in  std_logic;

		address_a : in  std_logic_vector(addrbits-1 downto 0);
		data_a    : in  std_logic_vector(databits-1 downto 0) := (others => '0');
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(databits-1 downto 0);

		address_b : in  std_logic_vector(addrbits-1 downto 0) := (others => '0');
		data_b    : in  std_logic_vector(databits-1 downto 0) := (others => '0');
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(databits-1 downto 0)
	);
end entity;

architecture a5 of DualPortRAM is
begin
	ram : entity work.dpram_dif
		generic map(addrbits, databits, addrbits, databits)
		port map(clock, address_a, data_a, '1', wren_a, q_a, '1', address_b, data_b, '1', wren_b, q_b, '1');
end architecture;


-- the VDP's sprite cache: one byte-enabled write port and one read port
library ieee;
use ieee.std_logic_1164.all;

entity obj_cache is
	port (
		byteena_a : in  std_logic_vector(3 downto 0) := (others => '1');
		clock     : in  std_logic := '1';
		data      : in  std_logic_vector(31 downto 0);
		rdaddress : in  std_logic_vector(6 downto 0);
		wraddress : in  std_logic_vector(6 downto 0);
		wren      : in  std_logic := '0';
		q         : out std_logic_vector(31 downto 0)
	);
end entity;

architecture a5 of obj_cache is
	signal we : std_logic_vector(3 downto 0);
begin
	gByte : for i in 0 to 3 generate
		we(i) <= wren and byteena_a(i);

		ram : entity work.dpram_dif
			generic map(7, 8, 7, 8)
			port map(clock => clock, address_a => rdaddress, q_a => q(8*i+7 downto 8*i),
			         address_b => wraddress, data_b => data(8*i+7 downto 8*i), wren_b => we(i));
	end generate;
end architecture;
