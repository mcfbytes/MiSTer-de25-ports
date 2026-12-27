-- SPDX-License-Identifier: GPL-3.0-or-later
-- An IS42VM16320G-shaped SDRAM for tb/de25/pc88_sdram_tb.vhd: CL2, burst 2, 4 banks, data only inside its valid window.
-- With STRICT it counts every broken time: tRCD tRP tRAS tRC tRFC tWR, setup and hold of the pins, the start-up, refresh gaps.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pc88_sdram_model is
	generic(
		NAME	:string;
		STRICT	:boolean	:=true;
		T_AC	:time	:=8 ns;		-- the -6 part at CL2
		T_OH	:time	:=2.5 ns;
		T_IS	:time	:=1.5 ns;
		T_IH	:time	:=1 ns;
		REF_GAP	:time	:=7812 ns;	-- 64 ms / 8192
		SHOW	:natural	:=20		-- messages of each kind: at the clock edge, and hold
	);
	port(
		ck		:in std_logic;
		cke,cs_n,ras_n,cas_n,we_n	:in std_logic;
		dqm		:in std_logic_vector(1 downto 0);
		ba		:in std_logic_vector(1 downto 0);
		a		:in std_logic_vector(12 downto 0);
		d		:in std_logic_vector(15 downto 0);
		q		:out std_logic_vector(15 downto 0)	:=(others=>'Z');
		errors	:out natural	:=0
	);
end pc88_sdram_model;

architecture sim of pc88_sdram_model is
	type mem_t is array(0 to 2**18-1) of std_logic_vector(15 downto 0);
	type time_t is array(0 to 3) of time;
	type row_t is array(0 to 3) of std_logic_vector(12 downto 0);
	type word_t is record
		v		:boolean;
		second	:boolean;
		d		:std_logic_vector(15 downto 0);
		m		:std_logic_vector(1 downto 0);
	end record;
	constant NONE	:word_t	:=(false,false,(others=>'0'),"11");
	signal took	:std_logic_vector(1 downto 0)	:="00";	-- bytes of a WRITE word taken at the last rising edge
	signal n_edge,n_hold	:natural	:=0;
begin
	process(ck)
		variable mem	:mem_t	:=(others=>(others=>'0'));
		variable open_b	:std_logic_vector(3 downto 0)	:="0000";
		variable t_act,t_pre	:time_t	:=(others=>-1 us);
		variable t_ref,t_wr		:time	:=-1 us;
		variable row	:row_t	:=(others=>(others=>'0'));
		variable w1,w2,cur	:word_t	:=NONE;
		variable wr2	:boolean	:=false;	-- the second word of a WRITE is due at this edge
		variable wr_at	:natural	:=0;
		variable cmd	:std_logic_vector(3 downto 0);
		variable b,n	:natural	:=0;
		variable refs	:natural	:=0;
		variable mrs,pall	:boolean	:=false;
		procedure err(s :string) is
		begin
			if STRICT then
				n:=n+1;
				if n<=SHOW then report NAME & ": " & s severity warning; end if;
			end if;
		end procedure;
		function fold(bk :natural; r :std_logic_vector(12 downto 0); c :std_logic_vector(9 downto 0)) return natural is
			variable x	:std_logic_vector(17 downto 0);
		begin
			assert (r(10 downto 8) & r(6) & r(4 downto 2))="0000000" report "address outside the bench's range" severity failure;
			x:=std_logic_vector(to_unsigned(bk,2)) & r(12 downto 11) & r(7) & r(5) & r(1 downto 0) & c;
			return to_integer(unsigned(x));
		end function;
		procedure put(at :natural) is
		begin
			for i in 0 to 1 loop
				if dqm(i)='0' then mem(at)(i*8+7 downto i*8):=d(i*8+7 downto i*8); t_wr:=now; end if;
			end loop;
			took<=not dqm;
			if dqm/="11" and is_x(d) then err("a WRITE of undriven data"); end if;
			if dqm/="11" and d'last_event<T_IS then err("data setup"); end if;
		end procedure;
	begin
		if rising_edge(ck) then
			took<="00";
			cmd:=cs_n & ras_n & cas_n & we_n;
			cur:=w1; w1:=w2; w2:=NONE;
			if w1.v and w1.second then w1.m:=dqm; end if;
			if cke='1' then
				if is_x(cmd) then err("unknown command"); end if;
				if cs_n'last_event<T_IS or ras_n'last_event<T_IS or cas_n'last_event<T_IS or we_n'last_event<T_IS
					or a'last_event<T_IS or ba'last_event<T_IS or dqm'last_event<T_IS then err("command setup"); end if;
				if wr2 then
					wr2:=false;
					if cmd/="0010" then put(wr_at); end if;
				end if;
				b:=to_integer(unsigned(ba));
				if cs_n='0' and cmd/="0111" and now-t_ref<80 ns then err("tRFC " & time'image(now-t_ref)); end if;
				case cmd is
				when "0011" =>
					if not mrs then err("ACTIVE before MODE REGISTER SET"); end if;
					if open_b(b)='1' then err("ACTIVE to an open bank"); end if;
					if now-t_pre(b)<18 ns then err("tRP"); end if;
					if now-t_act(b)<60 ns then err("tRC"); end if;
					open_b(b):='1'; row(b):=a; t_act(b):=now;
				when "0101" | "0100" =>
					if open_b(b)='0' then err("READ or WRITE to a closed bank"); end if;
					if now-t_act(b)<18 ns then err("tRCD"); end if;
					if a(10)='1' then err("auto precharge"); end if;
					wr_at:=fold(b,row(b),a(9 downto 0));
					if cmd="0101" then
						w1:=(true,false,mem(wr_at),dqm);
						w2:=(true,true,mem(fold(b,row(b),a(9 downto 1) & not a(0))),"11");
					else
						put(wr_at);
						wr_at:=fold(b,row(b),a(9 downto 1) & not a(0)); wr2:=true;
						if cur.v or w1.v then err("a WRITE into read data"); end if;
					end if;
				when "0010" =>
					if a(10)='0' then err("PRECHARGE of one bank"); end if;
					for i in 0 to 3 loop
						if open_b(i)='1' then
							if now-t_act(i)<42 ns then err("tRAS " & time'image(now-t_act(i))); end if;
							if now-t_wr<15 ns then err("tWR " & time'image(now-t_wr)); end if;
							t_pre(i):=now;
						end if;
					end loop;
					open_b:="0000"; pall:=true;
				when "0001" =>
					if open_b/="0000" then err("REFRESH with a row open"); end if;
					for i in 0 to 3 loop
						if now-t_pre(i)<18 ns then err("tRP to REFRESH"); end if;
						if now-t_act(i)<60 ns then err("tRC to REFRESH"); end if;
					end loop;
					if mrs and now-t_ref>REF_GAP then err("refresh gap " & time'image(now-t_ref)); end if;
					if not pall then err("REFRESH before PRECHARGE ALL"); end if;
					t_ref:=now; refs:=refs+1;
				when "0000" =>
					if ba/="00" or a/="0000000100001" then err("mode register not CL2, burst 2"); end if;
					if refs<8 then err("MODE REGISTER SET before 8 REFRESH"); end if;
					mrs:=true;
				when others => null;
				end case;
			end if;
			-- the word of a READ two edges ago is on the pins from tAC after the last edge to tOH after this one
			for i in 0 to 1 loop
				if cur.v and cur.m(i)='0' then
					q(i*8+7 downto i*8)<=transport (others=>'X') after T_OH, cur.d(i*8+7 downto i*8) after T_AC;
				else
					q(i*8+7 downto i*8)<=transport (others=>'Z') after T_OH;
				end if;
			end loop;
			n_edge<=n;
		end if;
	end process;

	errors<=n_edge+n_hold;

	-- hold: no pin may move for tIH after a rising edge, and no byte of d that a WRITE took there
	process(cs_n,ras_n,cas_n,we_n,a,ba,dqm,d)
		variable was	:std_logic_vector(15 downto 0)	:=(others=>'U');
		variable n	:natural	:=0;
		procedure err(s :string) is
		begin
			n:=n+1;
			if n<=SHOW then report NAME & ": " & s severity warning; end if;
		end procedure;
	begin
		if STRICT and now>T_IH and ck='1' and ck'last_event<T_IH then
			if cs_n'event or ras_n'event or cas_n'event or we_n'event or a'event or ba'event or dqm'event then err("command hold"); end if;
			for i in 0 to 1 loop
				if took(i)='1' and d(i*8+7 downto i*8)/=was(i*8+7 downto i*8) then err("data hold"); end if;
			end loop;
		end if;
		was:=d; n_hold<=n;
	end process;
end sim;
