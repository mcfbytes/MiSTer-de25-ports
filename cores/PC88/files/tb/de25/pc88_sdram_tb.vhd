-- SPDX-License-Identifier: GPL-3.0-or-later
-- The DE25 copy of the SDRAM controller beside upstream's, clock by clock, each on its own chip: the same random clients (CPU
-- and text DMA reads and writes, graphic planes with an ALU in the loop, video, FD emulator, track buffer, ADPCM).
-- Every output must be equal in every clock, but the video's, which may be one clock later and must have the same data.
-- Run by tb/de25/pc88_sdram.sh.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity pc88_sdram_tb is
	generic(
		PHASE	:natural	:=8500;		-- SDRAM_CLK after memclk, ps (de25/core_mhz)
		D_OUT	:natural	:=2500;		-- controller to chip, ps, clock and commands alike
		D_IN	:natural	:=2500;		-- chip to controller, ps
		CYCLES	:natural	:=400000;
		SEED	:positive	:=1;
		FAST	:natural	:=0;		-- 1: the CPU at 8 MHz
		SAME	:natural	:=0;		-- 1: both controllers are upstream's file: one reset for both
		SHOW	:natural	:=20		-- chip messages of each kind
	);
end pc88_sdram_tb;

architecture sim of pc88_sdram_tb is
	constant T		:time	:=13176 ps;
	constant AW		:integer	:=25;
	subtype slv8 is std_logic_vector(7 downto 0);
	subtype slv16 is std_logic_vector(15 downto 0);
	subtype adr_t is std_logic_vector(AW-1 downto 0);
	type b2 is array(0 to 1) of std_logic;
	type v8 is array(0 to 1) of slv8;
	type v16 is array(0 to 1) of slv16;
	type va is array(0 to 1) of std_logic_vector(12 downto 0);
	type v2 is array(0 to 1) of std_logic_vector(1 downto 0);
	type n2 is array(0 to 1) of natural;
	-- 0 is upstream's (de25 false), 1 the copy; component ports as the entities have them
	component upstream_sdram is
	generic(CAWIDTH,AWIDTH,CLKMHZ,REFCYC :integer);
	port(
		PMEMCKE,PMEMCS_N,PMEMRAS_N,PMEMCAS_N,PMEMWE_N,PMEMUDQ,PMEMLDQ,PMEMBA1,PMEMBA0	:out std_logic;
		PMEMADR	:out std_logic_vector(12 downto 0); PMEMDAT :inout slv16;
		CPUADR	:in adr_t; CPURDAT :out slv8; CPUWDAT :in slv8; CPUWR,CPURD,CPURDV2 :in std_logic;
		CPUWAIT,CPUCLK,CPURSTn	:out std_logic; MRAMDAT :out slv8;
		SUBADR	:in adr_t; SUBRDAT :out slv8; SUBWDAT :in slv8; SUBWR,SUBRD :in std_logic;
		SUBWAIT,SUBCLK,SUBCE_R,SUBCE_F,CPUCE_R,CPUCE_F	:out std_logic;
		ALURD0,ALURD1,ALURD2	:out slv8; VRAMRSEL :in integer range 0 to 3;
		ALUCWD	:out slv8; ALUWD0,ALUWD1,ALUWD2 :in slv8; VRAMWE :in std_logic_vector(3 downto 0);
		VIDADR	:in adr_t; VIDDAT0,VIDDAT1,VIDDAT2 :out slv8; VIDRD :in std_logic; VIDWAIT :out std_logic;
		FDEADR	:in adr_t; FDEREQ,FDEWR :in std_logic; FDERDAT :out slv16; FDEWDAT :in slv16; FDEACK :out std_logic;
		FECADR	:in adr_t; FECREQ,FECWR :in std_logic; FECRDAT :out slv16; FECWDAT :in slv16; FECACK :out std_logic;
		SNDADR	:in adr_t; SNDREQ,SNDWR :in std_logic; SNDRDAT :out slv8; SNDWDAT :in slv8; SNDACK :out std_logic;
		SNDH_Ln	:in std_logic; monout :out slv8; CLOCKM,memclk,rstn :in std_logic
	);
	end component;
	component SDRAMCde0cvDEMU2 is
	generic(CAWIDTH,AWIDTH,CLKMHZ,REFCYC :integer);
	port(
		PMEMCKE,PMEMCS_N,PMEMRAS_N,PMEMCAS_N,PMEMWE_N,PMEMUDQ,PMEMLDQ,PMEMBA1,PMEMBA0	:out std_logic;
		PMEMADR	:out std_logic_vector(12 downto 0); PMEMDAT :inout slv16;
		CPUADR	:in adr_t; CPURDAT :out slv8; CPUWDAT :in slv8; CPUWR,CPURD,CPURDV2 :in std_logic;
		CPUWAIT,CPUCLK,CPURSTn	:out std_logic; MRAMDAT :out slv8;
		SUBADR	:in adr_t; SUBRDAT :out slv8; SUBWDAT :in slv8; SUBWR,SUBRD :in std_logic;
		SUBWAIT,SUBCLK,SUBCE_R,SUBCE_F,CPUCE_R,CPUCE_F	:out std_logic;
		ALURD0,ALURD1,ALURD2	:out slv8; VRAMRSEL :in integer range 0 to 3;
		ALUCWD	:out slv8; ALUWD0,ALUWD1,ALUWD2 :in slv8; VRAMWE :in std_logic_vector(3 downto 0);
		VIDADR	:in adr_t; VIDDAT0,VIDDAT1,VIDDAT2 :out slv8; VIDRD :in std_logic; VIDWAIT :out std_logic;
		FDEADR	:in adr_t; FDEREQ,FDEWR :in std_logic; FDERDAT :out slv16; FDEWDAT :in slv16; FDEACK :out std_logic;
		FECADR	:in adr_t; FECREQ,FECWR :in std_logic; FECRDAT :out slv16; FECWDAT :in slv16; FECACK :out std_logic;
		SNDADR	:in adr_t; SNDREQ,SNDWR :in std_logic; SNDRDAT :out slv8; SNDWDAT :in slv8; SNDACK :out std_logic;
		SNDH_Ln	:in std_logic; monout :out slv8; CLOCKM,memclk,rstn :in std_logic
	);
	end component;
	signal ck	:std_logic	:='0';
	signal go	:std_logic	:='0';
	signal clockm	:std_logic;
	signal rst	:b2	:=('0','0');
	signal stop	:boolean	:=false;
	-- pins
	signal cke,csn,rasn,casn,wen,udq,ldq,ba1,ba0	:b2;
	signal adr	:va;
	signal dq0,dq1	:slv16;
	signal cck	:b2	:=('0','0');
	signal ccke,ccsn,crasn,ccasn,cwen	:b2;
	signal cdqm,cba	:v2;
	signal cadr	:va;
	signal cd,cq	:v16;
	signal cerr	:n2;
	-- clients, common to both
	signal cpuadr,subadr,vidadr,fdeadr,fecadr,sndadr	:adr_t	:=(others=>'0');
	signal cpuwd,sndwd	:slv8	:=x"00";
	signal cpuwr,cpurd,cpuv2,vidrd,fdereq,fdewr,fecreq,fecwr,sndreq,sndwr	:std_logic	:='0';
	signal fdewd,fecwd	:slv16	:=x"0000";
	signal rsel	:integer range 0 to 3	:=0;
	signal vwe	:std_logic_vector(3 downto 0)	:="0000";
	-- answers
	signal cpurdat,mramdat,rd0,rd1,rd2,aw0,aw1,aw2,sndrdat,vd0,vd1,vd2,alucwd	:v8;
	signal cpuwait,cer,cef,scer,scef,vidwait,fdeack,fecack,sndack,cpurstn	:b2;
	signal fderdat,fecrdat	:v16;
	signal bad,vbad,cpus,vids,fdes,fecs,snds	:natural	:=0;
	shared variable s1	:positive	:=SEED;
	shared variable s2	:positive	:=77;
	impure function rnd(n :positive) return natural is
		variable r	:real;
	begin
		uniform(s1,s2,r); return integer(floor(r*real(n))) mod n;
	end function;
	impure function rvec(w :positive) return std_logic_vector is
		variable v	:std_logic_vector(w-1 downto 0);
	begin
		for i in v'range loop
			if rnd(2)=1 then v(i):='1'; else v(i):='0'; end if;
		end loop;
		return v;
	end function;
	-- a word near the start of a region: few places, so that writes are read back
	impure function place(base :natural) return adr_t is
	begin
		return std_logic_vector(to_unsigned(base+rnd(48)+rnd(2)*1024,AW));
	end function;
	procedure clocks(signal c :in std_logic; n :natural) is
	begin
		for i in 1 to n loop wait until rising_edge(c); end loop;
	end procedure;
begin
	ck<=not ck after T/2 when not stop;
	go<='1' after 20*T+3 ns;
	clockm<='1' when FAST=1 else '0';
	-- the copy's controller leaves reset one clock later than upstream's: let go one earlier here, so the rounds run together
	process(ck)
		variable r	:std_logic_vector(3 downto 0)	:="0000";
	begin
		if rising_edge(ck) then r:=r(2 downto 0) & go; rst<=(r(1),r(0));
			if SAME=1 then rst(1)<=r(1); end if;
		end if;
	end process;

	ref	:upstream_sdram generic map(10,AW,75,7) port map(
		cke(0),csn(0),rasn(0),casn(0),wen(0),udq(0),ldq(0),ba1(0),ba0(0),adr(0),dq0,
		cpuadr,cpurdat(0),cpuwd,cpuwr,cpurd,cpuv2,cpuwait(0),open,cpurstn(0),mramdat(0),
		subadr,open,x"00",'0','0',open,open,scer(0),scef(0),cer(0),cef(0),
		rd0(0),rd1(0),rd2(0),rsel,alucwd(0),aw0(0),aw1(0),aw2(0),vwe,
		vidadr,vd0(0),vd1(0),vd2(0),vidrd,vidwait(0),
		fdeadr,fdereq,fdewr,fderdat(0),fdewd,fdeack(0),
		fecadr,fecreq,fecwr,fecrdat(0),fecwd,fecack(0),
		sndadr,sndreq,sndwr,sndrdat(0),sndwd,sndack(0),'0',open,clockm,ck,rst(0));
	dut	:SDRAMCde0cvDEMU2 generic map(10,AW,75,7) port map(
		cke(1),csn(1),rasn(1),casn(1),wen(1),udq(1),ldq(1),ba1(1),ba0(1),adr(1),dq1,
		cpuadr,cpurdat(1),cpuwd,cpuwr,cpurd,cpuv2,cpuwait(1),open,cpurstn(1),mramdat(1),
		subadr,open,x"00",'0','0',open,open,scer(1),scef(1),cer(1),cef(1),
		rd0(1),rd1(1),rd2(1),rsel,alucwd(1),aw0(1),aw1(1),aw2(1),vwe,
		vidadr,vd0(1),vd1(1),vd2(1),vidrd,vidwait(1),
		fdeadr,fdereq,fdewr,fderdat(1),fdewd,fdeack(1),
		fecadr,fecreq,fecwr,fecrdat(1),fecwd,fecack(1),
		sndadr,sndreq,sndwr,sndrdat(1),sndwd,sndack(1),'0',open,clockm,ck,rst(1));

	-- the board: SDRAM_CLK at its phase, the pads' and tracks' delay each way
	cck(0)<=transport ck after (6588+2500)*1 ps;		-- upstream's 180 degrees; the reference keeps 2.5 ns each way, whatever the copy gets
	cck(1)<=transport ck after (PHASE+D_OUT)*1 ps;
	cd(0)<=transport dq0 after 2500 ps;
	cd(1)<=transport dq1 after D_OUT*1 ps;
	dq0<=transport cq(0) after 2500 ps;
	dq1<=transport cq(1) after D_IN*1 ps;
	chips	:for i in 0 to 1 generate
		constant D	:time	:=(1-i)*2500 ps + i*D_OUT*1 ps;
	begin
		ccke(i)<=transport cke(i) after D;
		ccsn(i)<=transport csn(i) after D;
		crasn(i)<=transport rasn(i) after D;
		ccasn(i)<=transport casn(i) after D;
		cwen(i)<=transport wen(i) after D;
		cdqm(i)<=transport udq(i) & ldq(i) after D;
		cba(i)<=transport ba1(i) & ba0(i) after D;
		cadr(i)<=transport adr(i) after D;
		-- the ALU: the planes just read, changed by the CPU's byte
		aw0(i)<=rd0(i) xor alucwd(i);
		aw1(i)<=rd1(i) or alucwd(i);
		aw2(i)<=rd2(i) and not alucwd(i);
	end generate;
	chip0	:entity work.pc88_sdram_model generic map("upstream",false) port map(cck(0),ccke(0),ccsn(0),crasn(0),ccasn(0),cwen(0),cdqm(0),cba(0),cadr(0),cd(0),cq(0),cerr(0));
	chip1	:entity work.pc88_sdram_model generic map(NAME=>"copy",STRICT=>true,SHOW=>SHOW) port map(cck(1),ccke(1),ccsn(1),crasn(1),ccasn(1),cwen(1),cdqm(1),cba(1),cadr(1),cd(1),cq(1),cerr(1));

	-- the CPU and the text DMA: one access at a time, held until the wait has come and gone
	cpu	:process
		variable g	:natural;
	begin
		wait until cpurstn(0)='1';
		loop
			clocks(ck,5+rnd(40));
			g:=rnd(6);
			case g is
			when 0 => cpuadr<=place(16#0000000#);
			when 1 | 2 => cpuadr<=place(16#0408000#);
			when others => cpuadr<=place(16#0420000#);
			end case;
			cpuwd<=rvec(8); rsel<=rnd(4); vwe<=rvec(4);
			if rnd(4)=0 then cpuv2<='0'; else cpuv2<='1'; end if;
			if rnd(2)=1 then cpuwr<='1'; else cpurd<='1'; end if;
			wait until rising_edge(ck) and cpuwait(0)='1';
			wait until rising_edge(ck) and cpuwait(0)='0';
			cpuwr<='0'; cpurd<='0'; cpus<=cpus+1;
		end loop;
	end process;

	-- the video, as GRAPHSCR polls it: every 3rd to 6th clock; the next request follows the later of the two answers
	video	:process begin
		wait until cpurstn(0)='1';
		loop
			clocks(ck,3+rnd(4)); if rnd(40)=0 then clocks(ck,rnd(300)); end if;
			vidadr<=place(16#0420000#); vidrd<='1';
			loop clocks(ck,3+rnd(3)); exit when vidwait=('1','1'); end loop;
			loop clocks(ck,3+rnd(3)); exit when vidwait=('0','0'); end loop;
			if vd0(0)/=vd0(1) or vd1(0)/=vd1(1) or vd2(0)/=vd2(1) or is_x(vd0(1)) or is_x(vd1(1)) or is_x(vd2(1)) then
				report "video data differs" severity error; vbad<=vbad+1;
			end if;
			vidrd<='0'; vids<=vids+1;
		end loop;
	end process;

	-- the three two-phase clients
	fde	:process begin
		wait until cpurstn(0)='1';
		loop
			clocks(ck,rnd(400)); fdeadr<=place(16#0800000#); fdewd<=rvec(16);
			if rnd(2)=1 then fdewr<='1'; else fdewr<='0'; end if;
			clocks(ck,1); fdereq<=not fdereq; clocks(ck,1);
			wait until rising_edge(ck) and fdeack(0)=fdereq; fdes<=fdes+1;
		end loop;
	end process;
	fec	:process begin
		wait until cpurstn(0)='1';
		loop
			clocks(ck,rnd(600)); fecadr<=place(16#0800000#); fecwd<=rvec(16);
			if rnd(2)=1 then fecwr<='1'; else fecwr<='0'; end if;
			clocks(ck,1); fecreq<=not fecreq; clocks(ck,1);
			wait until rising_edge(ck) and fecack(0)=fecreq; fecs<=fecs+1;
		end loop;
	end process;
	snd	:process begin
		wait until cpurstn(0)='1';
		loop
			clocks(ck,rnd(900)); sndadr<=place(16#0600000#); sndwd<=rvec(8);
			if rnd(2)=1 then sndwr<='1'; else sndwr<='0'; end if;
			clocks(ck,1); sndreq<=not sndreq; clocks(ck,1);
			wait until rising_edge(ck) and sndack(0)=sndreq; snds<=snds+1;
		end loop;
	end process;

	-- clock by clock: every answer, every wait, every clock enable
	compare	:process(ck)
		variable late	:natural	:=0;
		-- 'U' in every bit: nothing has been read yet
		function known(v :slv8) return boolean is
		begin
			return v="UUUUUUUU" or not is_x(v);
		end function;
		procedure same(ok :boolean; what :string) is
		begin
			if not ok then
				bad<=bad+1;
				if bad<20 then report what & " differs" severity error; end if;
			end if;
		end procedure;
	begin
		if rising_edge(ck) and cpurstn(0)='1' then
			same(cpurstn(1)='1',"CPURSTn");
			same(cpuwait(0)=cpuwait(1),"CPUWAIT"); same(cpurdat(0)=cpurdat(1),"CPURDAT"); same(mramdat(0)=mramdat(1),"MRAMDAT");
			same(cer(0)=cer(1) and cef(0)=cef(1),"CPUCE"); same(scer(0)=scer(1) and scef(0)=scef(1),"SUBCE");
			same(rd0(0)=rd0(1) and rd1(0)=rd1(1) and rd2(0)=rd2(1),"ALURD");
			same(fdeack(0)=fdeack(1) and fderdat(0)=fderdat(1),"FDE"); same(fecack(0)=fecack(1) and fecrdat(0)=fecrdat(1),"FEC");
			same(sndack(0)=sndack(1) and sndrdat(0)=sndrdat(1),"SND");
			same(known(cpurdat(1)) and known(fderdat(1)(7 downto 0)) and known(rd0(1)) and known(sndrdat(1)),"unknown data: a word");
			-- the copy's video wait may fall one clock after upstream's, and never rise apart
			if vidwait(0)=vidwait(1) then late:=0; else late:=late+1; end if;
			same(late<=1 and not (vidwait(0)='1' and vidwait(1)='0'),"VIDWAIT");
		end if;
	end process;

	process begin
		wait until cpurstn(0)='1' for 1 ms;
		assert cpurstn(0)='1' report "the start-up never ended" severity failure;
		clocks(ck,CYCLES); stop<=true;
		report "accesses: CPU " & natural'image(cpus) & ", video " & natural'image(vids) & ", FDE " & natural'image(fdes)
			& ", FEC " & natural'image(fecs) & ", SND " & natural'image(snds);
		if bad=0 and vbad=0 and cerr(1)=0 and cpus>CYCLES/200 and vids>CYCLES/200 and fdes>100 and fecs>100 and snds>100 then
			report "PASS";
		else
			report "FAIL: " & natural'image(bad+vbad) & " differences, " & natural'image(cerr(1)) & " chip errors";
		end if;
		wait;
	end process;
end sim;
