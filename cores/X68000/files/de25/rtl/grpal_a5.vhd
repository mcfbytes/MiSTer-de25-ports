-- rtl/GPALETTE/grpal.vhd for the DE25-Nano: tb/de25/x68k_vhdl.py holds the edits and checks this copy
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_arith.all;
use ieee.std_logic_unsigned.all;

entity grpal is
port(
	cs		:in std_logic;
	addr	:in std_logic_vector(7 downto 0);
	wdat	:in std_logic_vector(15 downto 0);
	rdat	:out std_logic_vector(15 downto 0);
	datoe	:out std_logic;
	rd		:in std_logic;
	wr		:in std_logic_vector(1 downto 0);
	
	gmode	:in std_logic;
	skel	:in std_logic	:='0';
	palnoh	:in std_logic_vector(7 downto 0);
	palnol	:in std_logic_vector(7 downto 0);
	palout	:out std_logic_vector(15 downto 0);
	palnoh2	:in std_logic_vector(7 downto 0) := (others=>'0');
	palnol2	:in std_logic_vector(7 downto 0) := (others=>'0');
	palout2	:out std_logic_vector(15 downto 0);
	palout_even	:out std_logic_vector(15 downto 0);
	palout2_odd	:out std_logic_vector(15 downto 0);
	
	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	vclk	:in std_logic;
	vid_ce  :in std_logic := '1';
	rstn	:in std_logic
);
end grpal;
architecture rtl of grpal is
signal	cs3,cs2,cs1,cs0	:std_logic;
signal	wr3,wr2,wr1,wr0	:std_logic;
signal	rdat3,rdat2,rdat1,rdat0	:std_logic_vector(7 downto 0);
signal	pdat3,pdat2,pdat1,pdat0	:std_logic_vector(7 downto 0);
signal	psel	:std_logic_vector(1 downto 0);
signal	psel2	:std_logic_vector(1 downto 0);
signal	red,grn,blu	:std_logic_vector(5 downto 0);
signal	palp,pals	:std_logic_vector(15 downto 0);
signal	palp2	:std_logic_vector(15 downto 0);
signal	paleven	:std_logic_vector(15 downto 0);
signal	palodd2	:std_logic_vector(15 downto 0);
signal	pdat3m,pdat2m,pdat1m,pdat0m	:std_logic_vector(7 downto 0);
signal	ssel	:std_logic;
signal	a5_waddr	:std_logic_vector(6 downto 0);
signal	a5_we	:std_logic_vector(3 downto 0);
signal	a5_wdat4,a5_rd	:std_logic_vector(31 downto 0);
signal	a5_h_q,a5_l_q,a5_h2_q,a5_l2_q	:std_logic_vector(15 downto 0);
component x68k_sdp_be is
generic(AW :integer; BYTES :integer);
port(
	wclk	:in std_logic;
	we		:in std_logic_vector(BYTES-1 downto 0);
	waddr	:in std_logic_vector(AW-1 downto 0);
	wdata	:in std_logic_vector(BYTES*8-1 downto 0);
	rclk	:in std_logic;
	raddr	:in std_logic_vector(AW-1 downto 0);
	q		:out std_logic_vector(BYTES*8-1 downto 0)
);
end component;
component gpram
	PORT
	(
		address_a		: IN STD_LOGIC_VECTOR (6 DOWNTO 0);
		address_b		: IN STD_LOGIC_VECTOR (6 DOWNTO 0);
		clock_a		: IN STD_LOGIC  := '1';
		clock_b		: IN STD_LOGIC ;
		data_a		: IN STD_LOGIC_VECTOR (7 DOWNTO 0);
		data_b		: IN STD_LOGIC_VECTOR (7 DOWNTO 0);
		wren_a		: IN STD_LOGIC  := '0';
		wren_b		: IN STD_LOGIC  := '0';
		q_a		: OUT STD_LOGIC_VECTOR (7 DOWNTO 0);
		q_b		: OUT STD_LOGIC_VECTOR (7 DOWNTO 0)
	);
END component;
begin
	cs3<=cs when addr(0)='1' else '0';
	cs2<=cs when addr(0)='1' else '0';
	cs1<=cs when addr(0)='0' else '0';
	cs0<=cs when addr(0)='0' else '0';
	
	wr3<=cs3 and wr(1);
	wr2<=cs2 and wr(0);
	wr1<=cs1 and wr(1);
	wr0<=cs0 and wr(0);
	
	datoe<=(cs3 or cs2 or cs1 or cs0) and rd;

	a5_waddr<=addr(7 downto 1);
	a5_we<=(wr3 and sys_ce) & (wr2 and sys_ce) & (wr1 and sys_ce) & (wr0 and sys_ce);
	a5_wdat4<=wdat & wdat;
	a5_cpu	:x68k_sdp_be generic map(AW=>7,BYTES=>4) port map(wclk=>sclk,we=>a5_we,waddr=>a5_waddr,wdata=>a5_wdat4,
		rclk=>sclk,raddr=>a5_waddr,q=>a5_rd);
	a5_h	:x68k_sdp_be generic map(AW=>7,BYTES=>2) port map(wclk=>sclk,we=>a5_we(3 downto 2),waddr=>a5_waddr,wdata=>wdat,
		rclk=>vclk,raddr=>palnoh(7 downto 1),q=>a5_h_q);
	a5_l	:x68k_sdp_be generic map(AW=>7,BYTES=>2) port map(wclk=>sclk,we=>a5_we(1 downto 0),waddr=>a5_waddr,wdata=>wdat,
		rclk=>vclk,raddr=>palnol(7 downto 1),q=>a5_l_q);
	a5_h2	:x68k_sdp_be generic map(AW=>7,BYTES=>2) port map(wclk=>sclk,we=>a5_we(3 downto 2),waddr=>a5_waddr,wdata=>wdat,
		rclk=>vclk,raddr=>palnoh2(7 downto 1),q=>a5_h2_q);
	a5_l2	:x68k_sdp_be generic map(AW=>7,BYTES=>2) port map(wclk=>sclk,we=>a5_we(1 downto 0),waddr=>a5_waddr,wdata=>wdat,
		rclk=>vclk,raddr=>palnol2(7 downto 1),q=>a5_l2_q);
	rdat3<=a5_rd(31 downto 24); rdat2<=a5_rd(23 downto 16); rdat1<=a5_rd(15 downto 8); rdat0<=a5_rd(7 downto 0);
	pdat3<=a5_h_q(15 downto 8); pdat2<=a5_h_q(7 downto 0); pdat1<=a5_l_q(15 downto 8); pdat0<=a5_l_q(7 downto 0);
	pdat3m<=a5_h2_q(15 downto 8); pdat2m<=a5_h2_q(7 downto 0); pdat1m<=a5_l2_q(15 downto 8); pdat0m<=a5_l2_q(7 downto 0);

	rdat(15 downto 8)<=	rdat3 when cs3='1' else
						rdat1 when cs1='1' else
						x"00";
	rdat(7 downto 0)<=	rdat2 when cs2='1' else
						rdat0 when cs0='1' else
						x"00";
	process(vclk)begin
		if rising_edge(vclk) then
			if(vid_ce = '1')then
				psel<=palnoh(0) & palnol(0);
				psel2<=palnoh2(0) & palnol2(0);
			end if;
		end if;
	end process;
	
	palp(15 downto 8)<=	pdat1 when gmode='0' and psel(1)='0' else
							pdat3 when gmode='0' and psel(1)='1' else
							pdat2 when gmode='1' and psel(1)='1' else
							pdat3 when gmode='1' and psel(1)='0' else
							(others=>'0');
	palp(7 downto 0)<=	pdat0 when gmode='0' and psel(0)='0' else
							pdat2 when gmode='0' and psel(0)='1' else
							pdat0 when gmode='1' and psel(0)='1' else
							pdat1 when gmode='1' and psel(0)='0' else
							(others=>'0');
	grn<=	('0' & pdat1(7 downto 3))+('0' & pdat3(7 downto 3));
	red<=	('0' & pdat1(2 downto 0) & pdat0(7 downto 6))+('0' & pdat3(2 downto 0) & pdat2(7 downto 6));
	blu<=	('0' & pdat0(5 downto 1))+('0' & pdat2(5 downto 1));
	
	pals<=grn(5 downto 1) & red(5 downto 1) & blu(5 downto 1) & pdat2(0);
	palout<=palp when skel='0' or psel(0)='0' else pals;

	palp2(15 downto 8)<=	pdat1m when gmode='0' and psel2(1)='0' else
							pdat3m when gmode='0' and psel2(1)='1' else
							pdat2m when gmode='1' and psel2(1)='1' else
							pdat3m when gmode='1' and psel2(1)='0' else
							(others=>'0');
	palp2(7 downto 0)<=	pdat0m when gmode='0' and psel2(0)='0' else
							pdat2m when gmode='0' and psel2(0)='1' else
							pdat0m when gmode='1' and psel2(0)='1' else
							pdat1m when gmode='1' and psel2(0)='0' else
							(others=>'0');
	palout2<=palp2;

	paleven(15 downto 8) <= pdat1 when gmode='0' else
		pdat2 when psel(1)='1' else pdat3;
	paleven(7 downto 0) <= pdat0 when gmode='0' else pdat1;
	palout_even <= paleven;

	palodd2(15 downto 8) <= pdat3m when gmode='0' else
		pdat2m when psel2(1)='1' else pdat3m;
	palodd2(7 downto 0) <= pdat2m when gmode='0' else pdat0m;
	palout2_odd <= palodd2;

end rtl;
