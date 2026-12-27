-- SPDX-License-Identifier: GPL-3.0-or-later
-- Upstream's TEXTRAM, graphbuf, font8ram and SUBMEM (library up) beside de25/rtl/pc88_ram_a5.vhd's (library work), the same
-- random ports on each, every output compared before every clock edge. pc88_ram1w1r and a5_tdp are VHDL stand-ins that do what
-- the contracts in pc88_ram_a5.sv and ram_a5.sv say; an address collision the device leaves open gives X.
-- Run by tb/de25/pc88_ram.sh.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity pc88_ram1w1r is
	generic(AW :integer; DW :integer);
	port(
		clock		:in std_logic;
		wraddress	:in std_logic_vector(AW-1 downto 0);
		data		:in std_logic_vector(DW-1 downto 0);
		wren		:in std_logic;
		rdaddress	:in std_logic_vector(AW-1 downto 0);
		q			:out std_logic_vector(DW-1 downto 0)
	);
end pc88_ram1w1r;
architecture sim of pc88_ram1w1r is
	type mem_t is array(0 to 2**AW-1) of std_logic_vector(DW-1 downto 0);
begin
	process(clock)
		variable m	:mem_t	:=(others=>(others=>'0'));
	begin
		if rising_edge(clock) then
			if wren='1' then m(to_integer(unsigned(wraddress))):=data; end if;
			q<=m(to_integer(unsigned(rdaddress)));
		end if;
	end process;
end sim;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity a5_tdp is
	generic(ABITS :integer; BYTES :integer; BSIZE :integer);
	port(
		clock		:in std_logic;
		address_a	:in std_logic_vector(ABITS-1 downto 0);
		data_a		:in std_logic_vector(BYTES*BSIZE-1 downto 0);
		wren_a		:in std_logic;
		byteena_a	:in std_logic_vector(BYTES-1 downto 0);
		q_a			:out std_logic_vector(BYTES*BSIZE-1 downto 0);
		address_b	:in std_logic_vector(ABITS-1 downto 0);
		data_b		:in std_logic_vector(BYTES*BSIZE-1 downto 0);
		wren_b		:in std_logic;
		byteena_b	:in std_logic_vector(BYTES-1 downto 0);
		q_b			:out std_logic_vector(BYTES*BSIZE-1 downto 0)
	);
end a5_tdp;
architecture sim of a5_tdp is
	type mem_t is array(0 to 2**ABITS-1) of std_logic_vector(BYTES*BSIZE-1 downto 0);
begin
	process(clock)
		variable m	:mem_t	:=(others=>(others=>'0'));
	begin
		if rising_edge(clock) then
			assert wren_b='0' report "port B writes" severity failure;
			-- the same port shows its new word, the other port's read of it is open
			q_b<=m(to_integer(unsigned(address_b)));
			if wren_a='1' then
				m(to_integer(unsigned(address_a))):=data_a;
				if address_a=address_b then q_b<=(others=>'X'); end if;
			end if;
			q_a<=m(to_integer(unsigned(address_a)));
		end if;
	end process;
end sim;

library ieee;
library up;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.addressmap_pkg.all;
entity pc88_ram_tb is
	generic(CYCLES :natural :=200000);
end pc88_ram_tb;
architecture sim of pc88_ram_tb is
	signal ck	:std_logic	:='0';
	signal aa,ab	:std_logic_vector(11 downto 0)	:=(others=>'0');
	signal d	:std_logic_vector(7 downto 0)	:=x"00";
	signal we,ce,ceb	:std_logic	:='0';
	signal adr	:std_logic_vector(24 downto 0)	:=(others=>'0');
	signal ldwr,swr	:std_logic	:='0';
	type q_t is array(0 to 4) of std_logic_vector(7 downto 0);
	signal u,w	:q_t;
	signal bad	:natural	:=0;
begin
	u1 :entity up.TEXTRAM generic map(8,12) port map(aa,ab,ck,d,x"00",we,'0',u(0),u(1),ce,ceb);
	w1 :entity work.TEXTRAM generic map(8,12) port map(aa,ab,ck,d,x"00",we,'0',w(0),w(1),ce,ceb);
	u2 :entity up.graphbuf port map(ck,d,ab(6 downto 0),aa(6 downto 0),we,u(2),ce);
	w2 :entity work.graphbuf port map(ck,d,ab(6 downto 0),aa(6 downto 0),we,w(2),ce);
	u3 :entity up.font8ram port map(ck,d,ab(10 downto 0),aa(10 downto 0),we,u(3));
	w3 :entity work.font8ram port map(ck,d,ab(10 downto 0),aa(10 downto 0),we,w(3));
	u4 :entity up.SUBMEM generic map(25) port map(adr,swr,d,u(4),aa(11 downto 0) & '0',d,ldwr,ck);
	w4 :entity work.SUBMEM generic map(25) port map(adr,swr,d,w(4),aa(11 downto 0) & '0',d,ldwr,ck);

	process
		variable s1,s2	:positive	:=5;
		variable r	:real;
		impure function rnd(n :positive) return natural is
		begin
			uniform(s1,s2,r); return integer(floor(r*real(n))) mod n;
		end function;
		impure function bit1(n :positive) return std_logic is	-- 1 in one clock of n
		begin
			if rnd(n)=0 then return '1'; else return '0'; end if;
		end function;
		variable a	:natural;
	begin
		for i in 0 to CYCLES loop
			-- few words, so that addresses meet; now and then a far one
			a:=rnd(8); if rnd(8)=0 then a:=rnd(4096); end if;
			aa<=std_logic_vector(to_unsigned(a,12));
			if rnd(3)/=0 then a:=rnd(8); end if;
			if rnd(4)/=0 then ab<=std_logic_vector(to_unsigned(a,12)); end if;
			d<=std_logic_vector(to_unsigned(rnd(256),8));
			we<=bit1(2); ce<=bit1(2); ceb<=bit1(2);
			-- the whole of the sub CPU's map in order first (the power-up contents), then a few places of it
			if i<65536 then adr<=std_logic_vector(unsigned(ADDR_SUBRAM(24 downto 0))+i); swr<='0'; ldwr<='0';
			else
				case rnd(4) is
				when 0 => adr<=std_logic_vector(unsigned(ADDR_SUBROM(24 downto 0))+rnd(16));
				when 1 => adr<=std_logic_vector(unsigned(ADDR_SUBRAM(24 downto 0))+rnd(65536));
				when others => adr<=std_logic_vector(unsigned(ADDR_SUBRAM(24 downto 0))+16#4000#+rnd(8)+2048*rnd(8));
				end case;
				swr<=bit1(2); ldwr<=bit1(3);
			end if;
			wait for 5 ns;
			for k in u'range loop
				-- before the first edge an output has no meaning
				if i>1 and u(k)/=w(k) then
					bad<=bad+1;
					if bad<10 then report "output " & integer'image(k) & " differs in clock " & integer'image(i) severity error; end if;
				end if;
			end loop;
			ck<='1'; wait for 5 ns; ck<='0';
		end loop;
		wait for 1 ns;
		if bad=0 then report "PASS"; else report "FAIL: " & integer'image(bad) & " differences"; end if;
		wait;
	end process;
end sim;
