-- SPDX-License-Identifier: GPL-3.0-or-later
-- Robotron's two-clock RAMs for the DE25-Nano: Agilex 5 has no RAM with two write ports on two clocks (de25/NOTES.md).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- one writer, one reader, each on its own clock: the ROMs
entity robotron_sdp_a5 is
	generic ( dWidth : integer := 8; aWidth : integer := 10 );
	port (
		wclk  : in  std_logic;
		we    : in  std_logic;
		waddr : in  std_logic_vector(aWidth-1 downto 0);
		d     : in  std_logic_vector(dWidth-1 downto 0);
		rclk  : in  std_logic;
		raddr : in  std_logic_vector(aWidth-1 downto 0);
		q     : out std_logic_vector(dWidth-1 downto 0)
	);
end entity;

architecture rtl of robotron_sdp_a5 is
	type ram_t is array(0 to (2**aWidth)-1) of std_logic_vector(dWidth-1 downto 0);
	signal ram : ram_t;
	attribute ramstyle : string;
	attribute ramstyle of ram : signal is "no_rw_check";
begin
	process(wclk)
	begin
		if rising_edge(wclk) then
			if we = '1' then
				ram(to_integer(unsigned(waddr))) <= d;
			end if;
		end if;
	end process;
	process(rclk)
	begin
		if rising_edge(rclk) then
			q <= ram(to_integer(unsigned(raddr)));
		end if;
	end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The CMOS RAM: both sides write. All writes are made on clk_b; a write of side A waits in a queue of four
-- for a clk_b edge on which side B does not write. clk_a and clk_b must be related (one PLL).
entity robotron_cmos_a5 is
	generic ( dWidth : integer := 4; aWidth : integer := 8 );
	port (
		clk_a  : in  std_logic;
		we_a   : in  std_logic;
		addr_a : in  std_logic_vector(aWidth-1 downto 0);
		d_a    : in  std_logic_vector(dWidth-1 downto 0);
		q_a    : out std_logic_vector(dWidth-1 downto 0);
		clk_b  : in  std_logic;
		we_b   : in  std_logic;
		addr_b : in  std_logic_vector(aWidth-1 downto 0);
		d_b    : in  std_logic_vector(dWidth-1 downto 0);
		q_b    : out std_logic_vector(dWidth-1 downto 0)
	);
end entity;

architecture rtl of robotron_cmos_a5 is
	type ram_t is array(0 to (2**aWidth)-1) of std_logic_vector(dWidth-1 downto 0);
	-- two copies with the same writes: one read on clk_a, one on clk_b
	signal ram_a, ram_b : ram_t;
	attribute ramstyle : string;
	attribute ramstyle of ram_a : signal is "no_rw_check";
	attribute ramstyle of ram_b : signal is "no_rw_check";
	type qa_t is array(0 to 3) of std_logic_vector(aWidth-1 downto 0);
	type qd_t is array(0 to 3) of std_logic_vector(dWidth-1 downto 0);
	signal queue_a : qa_t;
	signal queue_d : qd_t;
	attribute ramstyle of queue_a : signal is "logic";
	attribute ramstyle of queue_d : signal is "logic";
	signal head, tail : unsigned(1 downto 0) := "00";
	signal pend, we : std_logic;
	signal waddr : std_logic_vector(aWidth-1 downto 0);
	signal wd, a_old, a_new : std_logic_vector(dWidth-1 downto 0);
	signal a_wrote : std_logic := '0';
begin
	process(clk_a)
	begin
		if rising_edge(clk_a) then
			if we_a = '1' then
				queue_a(to_integer(head)) <= addr_a;
				queue_d(to_integer(head)) <= d_a;
				head <= head + 1;
			end if;
			a_wrote <= we_a;
			a_new <= d_a;
			a_old <= ram_a(to_integer(unsigned(addr_a)));
		end if;
	end process;
	q_a <= a_new when a_wrote = '1' else a_old;

	pend  <= '1' when head /= tail else '0';
	we    <= we_b or pend;
	waddr <= addr_b when we_b = '1' else queue_a(to_integer(tail));
	wd    <= d_b    when we_b = '1' else queue_d(to_integer(tail));

	process(clk_b)
	begin
		if rising_edge(clk_b) then
			if we = '1' then
				ram_a(to_integer(unsigned(waddr))) <= wd;
				ram_b(to_integer(unsigned(waddr))) <= wd;
			end if;
			if pend = '1' and we_b = '0' then
				tail <= tail + 1;
			end if;
		end if;
	end process;

	-- side B reads back what it writes, as the DE10's RAM does
	process(clk_b)
	begin
		if rising_edge(clk_b) then
			if we_b = '1' then
				q_b <= d_b;
			else
				q_b <= ram_b(to_integer(unsigned(addr_b)));
			end if;
		end if;
	end process;
end architecture;
