-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/spram.vhd, dpram.vhd and sprom.vhd on Agilex 5: the same entities, generics and ports over sms_ram_a5.sv's
-- inferred RAMs (tb/de25/sms_ram.sh). Only the settings the core uses are built; others stop the build.

library ieee;
use ieee.std_logic_1164.all;

package sms_ram_a5_pkg is
	component sms_a5_sp
		generic (AW : integer; DW : integer);
		port (
			clk  : in  std_logic;
			addr : in  std_logic_vector(AW-1 downto 0);
			d    : in  std_logic_vector(DW-1 downto 0);
			we   : in  std_logic;
			q    : out std_logic_vector(DW-1 downto 0));
	end component;

	component sms_a5_tdp
		generic (AW : integer; DW : integer; OLD : integer; FILL : integer);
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
end package;


library ieee;
use ieee.std_logic_1164.all;
use work.sms_ram_a5_pkg.all;

entity spram is
	generic (
		init_file     : string := "none";
		widthad_a     : natural;
		width_a       : natural := 8;
		outdata_reg_a : string := "UNREGISTERED"
	);
	port (
		address : in  std_logic_vector(widthad_a-1 downto 0);
		clock   : in  std_logic;
		data    : in  std_logic_vector(width_a-1 downto 0);
		wren    : in  std_logic;
		q       : out std_logic_vector(width_a-1 downto 0)
	);
end entity;

architecture a5 of spram is
begin
	assert init_file = "none" and outdata_reg_a = "UNREGISTERED"
		report "spram: no DE25 form for an init file or an output register" severity failure;

	ram : sms_a5_sp
		generic map (AW => widthad_a, DW => width_a)
		port map (clk => clock, addr => address, d => data, we => wren, q => q);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.sms_ram_a5_pkg.all;

entity dpram is
	generic (
		init_file       : string := " ";
		widthad_a       : natural;
		width_a         : natural := 8;
		mixed_port_rdwr : string := "DONT_CARE";
		outdata_reg_a   : string := "UNREGISTERED";
		outdata_reg_b   : string := "UNREGISTERED"
	);
	port (
		address_a : in  std_logic_vector(widthad_a-1 downto 0);
		address_b : in  std_logic_vector(widthad_a-1 downto 0);
		clock_a   : in  std_logic;
		clock_b   : in  std_logic;
		data_a    : in  std_logic_vector(width_a-1 downto 0);
		data_b    : in  std_logic_vector(width_a-1 downto 0);
		wren_a    : in  std_logic := '1';
		wren_b    : in  std_logic := '1';
		q_a       : out std_logic_vector(width_a-1 downto 0);
		q_b       : out std_logic_vector(width_a-1 downto 0)
	);
end entity;

architecture a5 of dpram is
begin
	assert init_file = " " and outdata_reg_a = "UNREGISTERED" and outdata_reg_b = "UNREGISTERED"
		report "dpram: no DE25 form for an init file or an output register" severity failure;

	-- clock_b is clock_a at every site (rtl/vdp.vhd)
	gOld : if mixed_port_rdwr = "OLD_DATA" generate
		ram : sms_a5_tdp
			generic map (AW => widthad_a, DW => width_a, OLD => 1, FILL => 0)
			port map (clk => clock_a,
			          addr_a => address_a, d_a => data_a, we_a => wren_a, q_a => q_a,
			          addr_b => address_b, d_b => data_b, we_b => wren_b, q_b => q_b);
	end generate;

	gDc : if mixed_port_rdwr /= "OLD_DATA" generate
		ram : sms_a5_tdp
			generic map (AW => widthad_a, DW => width_a, OLD => 0, FILL => 0)
			port map (clk => clock_a,
			          addr_a => address_a, d_a => data_a, we_a => wren_a, q_a => q_a,
			          addr_b => address_b, d_b => data_b, we_b => wren_b, q_b => q_b);
	end generate;
end architecture;


-- the internal BIOS: contents from the .mif through ram_init_file, the form the SNES port's DSP ROMs run with
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sprom is
	generic (
		init_file     : string := "";
		widthad_a     : natural;
		width_a       : natural := 8;
		outdata_reg_a : string := "UNREGISTERED"
	);
	port (
		address : in  std_logic_vector(widthad_a-1 downto 0);
		clock   : in  std_logic;
		q       : out std_logic_vector(width_a-1 downto 0)
	);
end entity;

architecture a5 of sprom is
	type mem_t is array(0 to 2**widthad_a-1) of std_logic_vector(width_a-1 downto 0);
	signal mem : mem_t;
	attribute ram_init_file : string;
	attribute ram_init_file of mem : signal is init_file;
	signal addr_q : integer range 0 to 2**widthad_a-1 := 0;
	signal we     : std_logic;
begin
	assert outdata_reg_a = "UNREGISTERED" report "sprom: no DE25 form for an output register" severity failure;

	we <= '0';
	process(clock)
	begin
		if rising_edge(clock) then
			if we = '1' then
				mem(to_integer(unsigned(address))) <= (others => '0');
			end if;
			addr_q <= to_integer(unsigned(address));
		end if;
	end process;

	q <= mem(addr_q);
end architecture;
