-- SPDX-License-Identifier: GPL-3.0-or-later
--------------------------------------------------------------------------------
-- pc88_ram_a5.vhd -- the PC-8801 core's RAM and ROM entities for the DE25-Nano (de25/NOTES.md, "Block RAM")
--
-- This program is free software; you can redistribute it and/or modify it under
-- the terms of the GNU General Public License as published by the Free Software
-- Foundation; either version 3 of the License, or (at your option) any later
-- version. It is distributed WITHOUT ANY WARRANTY; see <https://www.gnu.org/licenses/>.
--
-- TEXTRAM, graphbuf, font8ram, fontram, KBTBLE0, KBTBLN, fecbuf, sectram and SUBMEM with upstream's names, generics, ports
-- and port defaults, on pc88_ram_a5.sv and the framework's ram_a5.sv. Listed in place of the nine original files.
--------------------------------------------------------------------------------

-- Port A writes and reads, port B only reads. Upstream registers the two addresses and reads the array after them,
-- so a write shows at once at either output, also while the reader's address is held.
library ieee;
use ieee.std_logic_1164.all;

entity TEXTRAM is
	generic(
		DWIDTH		:integer	:=8;
		AWIDTH		:integer	:=12
	);
	port(
		address_a	:in std_logic_vector(AWIDTH-1 downto 0);
		address_b	:in std_logic_vector(AWIDTH-1 downto 0);
		clock		:in std_logic := '1';
		data_a		:in std_logic_vector(DWIDTH-1 downto 0);
		data_b		:in std_logic_vector(DWIDTH-1 downto 0);
		wren_a		:in std_logic := '0';
		wren_b		:in std_logic := '0';
		q_a			:out std_logic_vector(DWIDTH-1 downto 0);
		q_b			:out std_logic_vector(DWIDTH-1 downto 0);
		ce_a		:in std_logic := '1';
		ce_b		:in std_logic := '1'
	);
end TEXTRAM;

architecture RTL of TEXTRAM is
	component a5_tdp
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
	end component;
	signal	hold_a,hold_b	:std_logic_vector(AWIDTH-1 downto 0)	:=(others=>'0');
	signal	next_a,next_b	:std_logic_vector(AWIDTH-1 downto 0);
	signal	we				:std_logic;
	signal	byp				:std_logic	:='0';
	signal	byp_q			:std_logic_vector(DWIDTH-1 downto 0)	:=(others=>'0');
	signal	ram_qb			:std_logic_vector(DWIDTH-1 downto 0);
	signal	zero			:std_logic_vector(DWIDTH-1 downto 0);
	signal	one				:std_logic_vector(0 downto 0);
begin
	next_a<=address_a when ce_a='1' else hold_a;
	next_b<=address_b when ce_b='1' else hold_b;
	we<=wren_a and ce_a;
	zero<=(others=>'0');
	one<="1";

	process(clock)begin
		if(clock'event and clock='1')then
			hold_a<=next_a;
			hold_b<=next_b;
			if(we='1' and next_a=next_b)then
				byp<='1';
			else
				byp<='0';
			end if;
			byp_q<=data_a;
		end if;
	end process;

	ram	:a5_tdp generic map(ABITS=>AWIDTH,BYTES=>1,BSIZE=>DWIDTH)port map(
		clock		=>clock,
		address_a	=>next_a,
		data_a		=>data_a,
		wren_a		=>we,
		byteena_a	=>one,
		q_a			=>q_a,
		address_b	=>next_b,
		data_b		=>zero,
		wren_b		=>'0',
		byteena_b	=>one,
		q_b			=>ram_qb
	);
	q_b<=byp_q when byp='1' else ram_qb;
end RTL;


-- One line of one plane: a write port and a read port, everything on ce, the data through a second register.
library ieee;
use ieee.std_logic_1164.all;

entity graphbuf is
	port(
		clock		:in std_logic := '1';
		data		:in std_logic_vector(7 downto 0);
		rdaddress	:in std_logic_vector(6 downto 0);
		wraddress	:in std_logic_vector(6 downto 0);
		wren		:in std_logic := '0';
		q			:out std_logic_vector(7 downto 0);
		ce			:in std_logic := '1'
	);
end graphbuf;

architecture RTL of graphbuf is
	component pc88_ram1w1r
	generic(AW :integer; DW :integer);
	port(
		clock		:in std_logic;
		wraddress	:in std_logic_vector(AW-1 downto 0);
		data		:in std_logic_vector(DW-1 downto 0);
		wren		:in std_logic;
		rdaddress	:in std_logic_vector(AW-1 downto 0);
		q			:out std_logic_vector(DW-1 downto 0)
	);
	end component;
	signal	hold,nxt	:std_logic_vector(6 downto 0)	:=(others=>'0');
	signal	we			:std_logic;
	signal	ram_q		:std_logic_vector(7 downto 0);
	signal	qr			:std_logic_vector(7 downto 0)	:=(others=>'0');
begin
	nxt<=rdaddress when ce='1' else hold;
	we<=wren and ce;
	process(clock)begin
		if(clock'event and clock='1')then
			hold<=nxt;
			if(ce='1')then
				qr<=ram_q;
			end if;
		end if;
	end process;
	ram	:pc88_ram1w1r generic map(AW=>7,DW=>8)port map(clock=>clock,wraddress=>wraddress,data=>data,wren=>we,
		rdaddress=>nxt,q=>ram_q);
	q<=qr;
end RTL;


library ieee;
use ieee.std_logic_1164.all;

entity font8ram is
	port(
		clock		:in std_logic := '1';
		data		:in std_logic_vector(7 downto 0);
		rdaddress	:in std_logic_vector(10 downto 0);
		wraddress	:in std_logic_vector(10 downto 0);
		wren		:in std_logic := '0';
		q			:out std_logic_vector(7 downto 0)
	);
end font8ram;

architecture RTL of font8ram is
	component pc88_ram1w1r
	generic(AW :integer; DW :integer);
	port(
		clock		:in std_logic;
		wraddress	:in std_logic_vector(AW-1 downto 0);
		data		:in std_logic_vector(DW-1 downto 0);
		wren		:in std_logic;
		rdaddress	:in std_logic_vector(AW-1 downto 0);
		q			:out std_logic_vector(DW-1 downto 0)
	);
	end component;
begin
	ram	:pc88_ram1w1r generic map(AW=>11,DW=>8)port map(clock=>clock,wraddress=>wraddress,data=>data,wren=>wren,
		rdaddress=>rdaddress,q=>q);
end RTL;


-- Upstream's altsyncram leaves a read of the word being written open (DONT_CARE); here it is the new word.
library ieee;
use ieee.std_logic_1164.all;

entity fontram is
	port(
		clock		:in std_logic := '1';
		data		:in std_logic_vector(7 downto 0);
		rdaddress	:in std_logic_vector(11 downto 0);
		wraddress	:in std_logic_vector(11 downto 0);
		wren		:in std_logic := '0';
		q			:out std_logic_vector(7 downto 0)
	);
end fontram;

architecture RTL of fontram is
	component pc88_ram1w1r
	generic(AW :integer; DW :integer);
	port(
		clock		:in std_logic;
		wraddress	:in std_logic_vector(AW-1 downto 0);
		data		:in std_logic_vector(DW-1 downto 0);
		wren		:in std_logic;
		rdaddress	:in std_logic_vector(AW-1 downto 0);
		q			:out std_logic_vector(DW-1 downto 0)
	);
	end component;
begin
	ram	:pc88_ram1w1r generic map(AW=>12,DW=>8)port map(clock=>clock,wraddress=>wraddress,data=>data,wren=>wren,
		rdaddress=>rdaddress,q=>q);
end RTL;


-- The two PS/2 scan code tables.
library ieee;
use ieee.std_logic_1164.all;

entity KBTBLE0 is
	port(
		address		:in std_logic_vector(7 downto 0);
		clock		:in std_logic := '1';
		q			:out std_logic_vector(7 downto 0)
	);
end KBTBLE0;

architecture RTL of KBTBLE0 is
begin
	rom	:entity work.spram generic map(addr_width=>8,data_width=>8,mem_init_file=>"rtl/PS2KB/kbtble0.hex")
		port map(clock=>clock,address=>address,q=>q);
end RTL;

library ieee;
use ieee.std_logic_1164.all;

entity KBTBLN is
	port(
		address		:in std_logic_vector(7 downto 0);
		clock		:in std_logic := '1';
		q			:out std_logic_vector(7 downto 0)
	);
end KBTBLN;

architecture RTL of KBTBLN is
begin
	rom	:entity work.spram generic map(addr_width=>8,data_width=>8,mem_init_file=>"rtl/PS2KB/kbtbln.hex")
		port map(clock=>clock,address=>address,q=>q);
end RTL;


-- True dual port, both ports on one clock (diskemu_mister.vhd ties clock_a and clock_b to sclk).
library ieee;
use ieee.std_logic_1164.all;

entity fecbuf is
	port(
		address_a	:in std_logic_vector(7 downto 0);
		address_b	:in std_logic_vector(7 downto 0);
		clock_a		:in std_logic := '1';
		clock_b		:in std_logic;
		data_a		:in std_logic_vector(15 downto 0);
		data_b		:in std_logic_vector(15 downto 0);
		wren_a		:in std_logic := '0';
		wren_b		:in std_logic := '0';
		q_a			:out std_logic_vector(15 downto 0);
		q_b			:out std_logic_vector(15 downto 0)
	);
end fecbuf;

architecture RTL of fecbuf is
begin
	ram	:entity work.dpram_dif generic map(addr_width_a=>8,data_width_a=>16,addr_width_b=>8,data_width_b=>16)
		port map(clock=>clock_a,address_a=>address_a,data_a=>data_a,wren_a=>wren_a,q_a=>q_a,
			address_b=>address_b,data_b=>data_b,wren_b=>wren_b,q_b=>q_b);
end RTL;

library ieee;
use ieee.std_logic_1164.all;

entity sectram is
	port(
		address_a	:in std_logic_vector(8 downto 0);
		address_b	:in std_logic_vector(8 downto 0);
		clock		:in std_logic := '1';
		data_a		:in std_logic_vector(7 downto 0);
		data_b		:in std_logic_vector(7 downto 0);
		wren_a		:in std_logic := '0';
		wren_b		:in std_logic := '0';
		q_a			:out std_logic_vector(7 downto 0);
		q_b			:out std_logic_vector(7 downto 0)
	);
end sectram;

architecture RTL of sectram is
begin
	ram	:entity work.dpram_dif generic map(addr_width_a=>9,data_width_a=>8,addr_width_b=>9,data_width_b=>8)
		port map(clock=>clock,address_a=>address_a,data_a=>data_a,wren_a=>wren_a,q_a=>q_a,
			address_b=>address_b,data_b=>data_b,wren_b=>wren_b,q_b=>q_b);
end RTL;


-- The sub CPU's ROM and RAM. Upstream fills them at power-up with FFh and with the FH's 00h/FFh pattern; here the
-- blocks hold the difference from those values, so blocks that start at zero read the same.
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use work.addressmap_pkg.all;

entity SUBMEM is
	generic(
		AWIDTH	:integer	:=25
	);
	port(
		ADR		:in std_logic_vector(AWIDTH-1 downto 0);
		WR		:in std_logic;
		WDAT	:in std_logic_vector(7 downto 0);
		RDAT	:out std_logic_vector(7 downto 0);

		LDADR	:in std_logic_vector(12 downto 0);
		LDDAT	:in std_logic_vector(7 downto 0);
		LDWR	:in std_logic;

		clk		:in std_logic
	);
end SUBMEM;

architecture RTL of SUBMEM is
	component pc88_ram1w1r
	generic(AW :integer; DW :integer);
	port(
		clock		:in std_logic;
		wraddress	:in std_logic_vector(AW-1 downto 0);
		data		:in std_logic_vector(DW-1 downto 0);
		wren		:in std_logic;
		rdaddress	:in std_logic_vector(AW-1 downto 0);
		q			:out std_logic_vector(DW-1 downto 0)
	);
	end component;
	signal	isrom,isram,ramwr	:std_logic;
	signal	bank				:std_logic_vector(2 downto 0);
	signal	selrom,selram		:std_logic	:='0';
	signal	ramodd				:std_logic;		-- the FH's value for every bit of the byte at ADR
	signal	ramoddr				:std_logic	:='0';
	signal	romd,romq,ramd,ramq	:std_logic_vector(7 downto 0);
begin
	isrom<='1' when ADR(AWIDTH-1 downto 13)=ADDR_SUBROM(AWIDTH-1 downto 13) else '0';
	isram<='1' when ADR(AWIDTH-1 downto 16)=ADDR_SUBRAM(AWIDTH-1 downto 16) and ADR(15 downto 14)="01" else '0';
	ramwr<=WR and isram;

	-- even addresses, by 2KB from 4000h: 00,FF,00,FF,FF,00,FF,00; odd addresses the opposite
	bank<=ADR(13 downto 11);
	with bank select ramodd<=
		not ADR(0)	when "001" | "011" | "100" | "110",
		ADR(0)		when others;

	romd<=not LDDAT;
	ramd<=WDAT xor (ramodd & ramodd & ramodd & ramodd & ramodd & ramodd & ramodd & ramodd);

	rom	:pc88_ram1w1r generic map(AW=>13,DW=>8)port map(clock=>clk,wraddress=>LDADR,data=>romd,wren=>LDWR,
		rdaddress=>ADR(12 downto 0),q=>romq);
	ram	:pc88_ram1w1r generic map(AW=>14,DW=>8)port map(clock=>clk,wraddress=>ADR(13 downto 0),data=>ramd,wren=>ramwr,
		rdaddress=>ADR(13 downto 0),q=>ramq);

	process(clk)begin
		if(clk'event and clk='1')then
			selrom<=isrom;
			selram<=isram;
			ramoddr<=ramodd;
		end if;
	end process;

	RDAT<=	not romq when selrom='1' else
			ramq xor (ramoddr & ramoddr & ramoddr & ramoddr & ramoddr & ramoddr & ramoddr & ramoddr) when selram='1' else
			x"FF";
end RTL;
