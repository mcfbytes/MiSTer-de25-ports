-- SPDX-License-Identifier: GPL-3.0-or-later
-- Bench stand-ins of tb/de25/vic20_vhdl.sh, analysed into library altera_mf (upstream's text) and into a5 (the build's):
-- upstream's altsyncram and scfifo as the core sets them, and the RAMs and the FIFO behind de25/rtl's VHDL.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package vic20_bench is
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	function pat(n : natural) return mem_t;                 -- stands for a .mif's contents
	function at(a : std_logic_vector) return natural;       -- an address; 0 if it is not known
end package;

package body vic20_bench is
	function pat(n : natural) return mem_t is
		variable m : mem_t(0 to n-1);
	begin
		for i in m'range loop m(i) := std_logic_vector(to_unsigned((i * 37 + i / 8) mod 256, 8)); end loop;
		return m;
	end function;
	function at(a : std_logic_vector) return natural is
	begin
		if is_x(a) then return 0; end if;
		return to_integer(unsigned(a));
	end function;
end package body;

library ieee;
use ieee.std_logic_1164.all;

-- one clock for both ports; an enable stops the read and the write, and q stays
entity altsyncram is
	generic (
		address_reg_b, clock_enable_input_a, clock_enable_input_b, clock_enable_output_a, clock_enable_output_b, indata_reg_b,
		intended_device_family, lpm_type, operation_mode, outdata_aclr_a, outdata_aclr_b, outdata_reg_a, outdata_reg_b,
		power_up_uninitialized, read_during_write_mode_port_a, read_during_write_mode_port_b, wrcontrol_wraddress_reg_b : string := "";
		numwords_a, numwords_b, widthad_a, widthad_b, width_a, width_b, width_byteena_a, width_byteena_b : natural := 1);
	port (
		address_a, address_b : in std_logic_vector(widthad_a-1 downto 0);
		clock0, clock1, clocken0, clocken1, wren_a, wren_b : in std_logic;
		data_a, data_b : in std_logic_vector(width_a-1 downto 0);
		q_a, q_b : out std_logic_vector(width_a-1 downto 0));
end entity;

architecture bench of altsyncram is
	type arr is array(natural range <>) of std_logic_vector(width_a-1 downto 0);
	signal mem : arr(0 to 2**widthad_a-1) := (others => (others => '0'));
begin
	process(clock0) begin
		if rising_edge(clock0) then
			if clocken0 = '1' then
				q_a <= mem(work.vic20_bench.at(address_a));
				if wren_a = '1' then mem(work.vic20_bench.at(address_a)) <= data_a; q_a <= data_a; end if;
			end if;
			if clocken1 = '1' then
				q_b <= mem(work.vic20_bench.at(address_b));
				if wren_b = '1' then mem(work.vic20_bench.at(address_b)) <= data_b; q_b <= data_b; end if;
			end if;
		end if;
	end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;

entity scfifo is
	generic (
		add_ram_output_register, intended_device_family, lpm_showahead, lpm_type, overflow_checking, underflow_checking,
		use_eab : string := "";
		lpm_numwords, lpm_width, lpm_widthu : natural := 1);
	port (
		aclr, clock, rdreq, wrreq : in std_logic;
		data : in std_logic_vector(7 downto 0);
		empty, full : out std_logic;
		q : out std_logic_vector(7 downto 0));
end entity;

architecture bench of scfifo is
	type arr is array(0 to 63) of std_logic_vector(7 downto 0);
	signal mem : arr;
	signal n, rp, wp : natural range 0 to 64 := 0;
begin
	empty <= '1' when n = 0 else '0';
	full  <= '1' when n = 64 else '0';
	process(clock, aclr)
		variable r, w : natural range 0 to 1;
	begin
		if aclr = '1' then
			n <= 0; rp <= 0; wp <= 0; q <= (others => '0');
		elsif rising_edge(clock) then
			r := 0; w := 0;
			if rdreq = '1' and n > 0 then r := 1; q <= mem(rp); rp <= (rp + 1) mod 64; end if;
			if wrreq = '1' and n < 64 then w := 1; mem(wp) <= data; wp <= (wp + 1) mod 64; end if;
			n <= n + w - r;
		end if;
	end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;

package altera_mf_components is
	component altsyncram is
		generic (
			address_reg_b, clock_enable_input_a, clock_enable_input_b, clock_enable_output_a, clock_enable_output_b, indata_reg_b,
			intended_device_family, lpm_type, operation_mode, outdata_aclr_a, outdata_aclr_b, outdata_reg_a, outdata_reg_b,
			power_up_uninitialized, read_during_write_mode_port_a, read_during_write_mode_port_b, wrcontrol_wraddress_reg_b : string := "";
			numwords_a, numwords_b, widthad_a, widthad_b, width_a, width_b, width_byteena_a, width_byteena_b : natural := 1);
		port (
			address_a, address_b : in std_logic_vector(widthad_a-1 downto 0);
			clock0, clock1, clocken0, clocken1, wren_a, wren_b : in std_logic;
			data_a, data_b : in std_logic_vector(width_a-1 downto 0);
			q_a, q_b : out std_logic_vector(width_a-1 downto 0));
	end component;
end package;

library ieee;
use ieee.std_logic_1164.all;

-- de25/rtl/ram_a5.sv's a5_dpram_dif, both ports alike, each reading the new word of its own write
entity a5_dpram_dif is
	generic (addr_width_a, data_width_a, addr_width_b, data_width_b : integer; mem_init_file : string);
	port (
		clock     : in  std_logic;
		address_a : in  std_logic_vector(addr_width_a-1 downto 0);
		data_a    : in  std_logic_vector(data_width_a-1 downto 0);
		enable_a, wren_a : in std_logic;
		q_a       : out std_logic_vector(data_width_a-1 downto 0);
		cs_a      : in  std_logic;
		address_b : in  std_logic_vector(addr_width_b-1 downto 0);
		data_b    : in  std_logic_vector(data_width_b-1 downto 0);
		enable_b, wren_b : in std_logic;
		q_b       : out std_logic_vector(data_width_b-1 downto 0);
		cs_b      : in  std_logic);
end entity;

architecture bench of a5_dpram_dif is
	type arr is array(natural range <>) of std_logic_vector(data_width_a-1 downto 0);
	signal mem : arr(0 to 2**addr_width_a-1) := (others => (others => '0'));
begin
	process(clock) begin
		if rising_edge(clock) then
			q_a <= mem(work.vic20_bench.at(address_a));
			q_b <= mem(work.vic20_bench.at(address_b));
			if wren_a = '1' and cs_a = '1' then mem(work.vic20_bench.at(address_a)) <= data_a; q_a <= data_a; end if;
			if wren_b = '1' and cs_b = '1' then mem(work.vic20_bench.at(address_b)) <= data_b; q_b <= data_b; end if;
		end if;
	end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;

-- its a5_dpram_difclk: port A writes, port B reads
entity a5_dpram_difclk is
	generic (addr_width_a, data_width_a, addr_width_b, data_width_b : integer; mem_init_file : string);
	port (
		clock0    : in  std_logic;
		address_a : in  std_logic_vector(addr_width_a-1 downto 0);
		data_a    : in  std_logic_vector(data_width_a-1 downto 0);
		enable_a, wren_a : in std_logic;
		q_a       : out std_logic_vector(data_width_a-1 downto 0);
		cs_a, clock1 : in std_logic;
		address_b : in  std_logic_vector(addr_width_b-1 downto 0);
		data_b    : in  std_logic_vector(data_width_b-1 downto 0);
		enable_b, wren_b : in std_logic;
		q_b       : out std_logic_vector(data_width_b-1 downto 0);
		cs_b      : in  std_logic);
end entity;

architecture bench of a5_dpram_difclk is
	signal mem : work.vic20_bench.mem_t(0 to 2**addr_width_a-1) := work.vic20_bench.pat(2**addr_width_a);
	signal qb  : std_logic_vector(7 downto 0);
begin
	q_a <= (others => '0');
	q_b <= qb when cs_b = '1' else (others => '1');
	process(clock0) begin
		if rising_edge(clock0) then
			if wren_a = '1' and cs_a = '1' then mem(work.vic20_bench.at(address_a)) <= data_a; end if;
		end if;
	end process;
	process(clock1) begin
		if rising_edge(clock1) then qb <= mem(work.vic20_bench.at(address_b)); end if;
	end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;

-- de25/rtl/snes_fifo_a5.sv: the first word of an empty FIFO shows one clock later than scfifo's empty falls
entity snes_fifo_a5 is
	generic (width, widthu : integer);
	port (
		clock, aclr, sclr : in std_logic;
		data  : in  std_logic_vector(width-1 downto 0);
		wrreq, rdreq : in std_logic;
		q     : out std_logic_vector(width-1 downto 0);
		empty, full : out std_logic;
		usedw : out std_logic_vector(widthu-1 downto 0));
end entity;

architecture bench of snes_fifo_a5 is
	constant size : natural := 2**widthu;
	type arr is array(0 to size-1) of std_logic_vector(width-1 downto 0);
	signal mem : arr;
	signal n, shown, rp, wp : natural range 0 to size := 0;     -- shown: the words a read can take
begin
	empty <= '1' when shown = 0 else '0';
	full  <= '1' when n = size else '0';
	usedw <= (others => '0');
	q     <= mem(rp);
	process(clock, aclr)
		variable r, w : natural range 0 to 1;
	begin
		if aclr = '1' then
			n <= 0; shown <= 0; rp <= 0; wp <= 0;
		elsif rising_edge(clock) then
			r := 0; w := 0;
			if rdreq = '1' and shown > 0 then r := 1; rp <= (rp + 1) mod size; end if;
			if wrreq = '1' and n < size then w := 1; mem(wp) <= data; wp <= (wp + 1) mod size; end if;
			n <= n + w - r;
			if n - r > 0 then shown <= n + w - r; else shown <= 0; end if;
		end if;
	end process;
end architecture;
