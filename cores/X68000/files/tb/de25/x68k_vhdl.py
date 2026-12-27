#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of the core's VHDL files that need a change, as edits: each de25/rtl/*_a5.vhd must be its
# original with exactly the replacements below (de25/NOTES.md, "VHDL copies"). VHDL has no preprocessor to use here.
# usage: tb/de25/x68k_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

HALF = '''component x68k_tdp_half is
generic(AW :integer; DW :integer);
port(
	clk_f	:in std_logic;
	addr_f	:in std_logic_vector(AW-1 downto 0);
	d_f		:in std_logic_vector(DW-1 downto 0);
	we_f	:in std_logic;
	q_f		:out std_logic_vector(DW-1 downto 0);
	clk_h	:in std_logic;
	addr_h	:in std_logic_vector(AW-1 downto 0);
	d_h		:in std_logic_vector(DW-1 downto 0);
	we_h	:in std_logic;
	q_h		:out std_logic_vector(DW-1 downto 0)
);
end component;
'''
SDP = '''component x68k_sdp_be is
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
'''
def sdp(name, bytes_, we, wdata, rclk, raddr, q):
	return ('\t%s\t:x68k_sdp_be generic map(AW=>7,BYTES=>%d) port map(wclk=>sclk,we=>%s,waddr=>a5_waddr,wdata=>%s,\n'
	        '\t\trclk=>%s,raddr=>%s,q=>%s);\n' % (name, bytes_, we, wdata, rclk, raddr, q))

# grpal: the four palette bytes behind each of its read addresses in one RAM
GP = []
for n, a, d, w, q, p in ((3, 'palnoh', '15 downto 8', 'wr3', 'rdat3', 'pdat3'), (2, 'palnoh', ' 7 downto 0', 'wr2', 'rdat2', 'pdat2'),
                         (1, 'palnol', '15 downto 8', 'wr1', 'rdat1', 'pdat1'), (0, 'palnol', ' 7 downto 0', 'wr0', 'rdat0', 'pdat0')):
	GP.append(("\tram%d\t:gpram port map(addr(7 downto 1),%s(7 downto 1),sclk,vclk,wdat(%s),(others=>'0'),%s and sys_ce,'0',%s,%s);\n" % (n, a, d, w, q, p), ''))
	GP.append(("\tram%dm\t:gpram port map(addr(7 downto 1),%s2(7 downto 1),sclk,vclk,wdat(%s),(others=>'0'),%s and sys_ce,'0',open,%sm);\n" % (n, a, d, w, p), ''))
last = GP[-1][0]
GP[-1] = (last,
	'\ta5_waddr<=addr(7 downto 1);\n'
	'\ta5_we<=(wr3 and sys_ce) & (wr2 and sys_ce) & (wr1 and sys_ce) & (wr0 and sys_ce);\n'
	'\ta5_wdat4<=wdat & wdat;\n' +
	sdp('a5_cpu', 4, 'a5_we', 'a5_wdat4', 'sclk', 'a5_waddr', 'a5_rd') +
	sdp('a5_h', 2, 'a5_we(3 downto 2)', 'wdat', 'vclk', 'palnoh(7 downto 1)', 'a5_h_q') +
	sdp('a5_l', 2, 'a5_we(1 downto 0)', 'wdat', 'vclk', 'palnol(7 downto 1)', 'a5_l_q') +
	sdp('a5_h2', 2, 'a5_we(3 downto 2)', 'wdat', 'vclk', 'palnoh2(7 downto 1)', 'a5_h2_q') +
	sdp('a5_l2', 2, 'a5_we(1 downto 0)', 'wdat', 'vclk', 'palnol2(7 downto 1)', 'a5_l2_q') +
	'\trdat3<=a5_rd(31 downto 24); rdat2<=a5_rd(23 downto 16); rdat1<=a5_rd(15 downto 8); rdat0<=a5_rd(7 downto 0);\n'
	'\tpdat3<=a5_h_q(15 downto 8); pdat2<=a5_h_q(7 downto 0); pdat1<=a5_l_q(15 downto 8); pdat0<=a5_l_q(7 downto 0);\n'
	'\tpdat3m<=a5_h2_q(15 downto 8); pdat2m<=a5_h2_q(7 downto 0); pdat1m<=a5_l2_q(15 downto 8); pdat0m<=a5_l2_q(7 downto 0);\n')

# sprregs: the eight sprite register bytes share both addresses
SP = []
for n in range(4):
	for h, i, b, d in (('h', 1, '15 downto 8', 'h'), ('l', 0, ' 7 downto 0', 'l')):
		SP.append(("\treg%d%s\t:sprreg port map(addr(9 downto 3),sprno,sclk,vclk,spr_wrdat_%s,(others=>'0'),reg%d_wr(%d) and sys_ce,'0',reg%drd(%s),reg%ddat(%s));\n"
		           % (n, h, d, n, i, n, b, n, b), ''))
last = SP[-1][0]
SP[-1] = (last,
	'\ta5_waddr<=addr(9 downto 3);\n'
	'\ta5_we<=(reg3_wr(1) and sys_ce) & (reg3_wr(0) and sys_ce) & (reg2_wr(1) and sys_ce) & (reg2_wr(0) and sys_ce) &\n'
	'\t\t(reg1_wr(1) and sys_ce) & (reg1_wr(0) and sys_ce) & (reg0_wr(1) and sys_ce) & (reg0_wr(0) and sys_ce);\n'
	'\ta5_wdat2<=spr_wrdat_h & spr_wrdat_l;\n'
	'\ta5_wdat8<=a5_wdat2 & a5_wdat2 & a5_wdat2 & a5_wdat2;\n' +
	sdp('a5_cpu', 8, 'a5_we', 'a5_wdat8', 'sclk', 'a5_waddr', 'a5_rd') +
	sdp('a5_vid', 8, 'a5_we', 'a5_wdat8', 'vclk', 'sprno', 'a5_vd') +
	'\treg3rd<=a5_rd(63 downto 48); reg2rd<=a5_rd(47 downto 32); reg1rd<=a5_rd(31 downto 16); reg0rd<=a5_rd(15 downto 0);\n'
	'\treg3dat<=a5_vd(63 downto 48); reg2dat<=a5_vd(47 downto 32); reg1dat<=a5_vd(31 downto 16); reg0dat<=a5_vd(15 downto 0);\n')

FE = []
for n in '01':
	for h, d in (('h', '15 downto 8'), ('l', ' 7 downto 0')):
		FE.append(("\tFEcache%s%s\t:CACHEMEMN generic map(8,8)port map(ramaddrwcf,fde_addr(7 downto 0),rclk,fclk,ramrdat(%s),fde_wdat(%s),e%scwr and ram_ce,fde_wr%s and fd_ce,ewdat%s(%s),fde_rdat%s(%s));\n"
		           % (n, h, d, d, n, n, n, d, n, d),
		           '' if h == 'h' else "\tFEcache%s\t:CACHEMEMN generic map(8,16)port map(ramaddrwcf,fde_addr(7 downto 0),rclk,fclk,ramrdat,fde_wdat,e%scwr and ram_ce,fde_wr%s and fd_ce,ewdat%s,fde_rdat%s);\n" % (n, n, n, n, n)))

EDITS = {
 ('rtl/GPALETTE/grpal.vhd', 'grpal_a5.vhd'): [(1, a, b) for a, b in GP] + [
  (1, 'signal\tssel\t:std_logic;\n',
      'signal\tssel\t:std_logic;\nsignal\ta5_waddr\t:std_logic_vector(6 downto 0);\nsignal\ta5_we\t:std_logic_vector(3 downto 0);\n'
      'signal\ta5_wdat4,a5_rd\t:std_logic_vector(31 downto 0);\nsignal\ta5_h_q,a5_l_q,a5_h2_q,a5_l2_q\t:std_logic_vector(15 downto 0);\n' + SDP)],
 ('rtl/SPRITE/sprregs.vhd', 'sprregs_a5.vhd'): [(1, a, b) for a, b in SP] + [
  (1, 'signal\tspr_bwr\t\t:std_logic_vector(1 downto 0);\n',
      'signal\tspr_bwr\t\t:std_logic_vector(1 downto 0);\nsignal\ta5_waddr\t:std_logic_vector(6 downto 0);\nsignal\ta5_we\t:std_logic_vector(7 downto 0);\n'
      'signal\ta5_wdat2\t:std_logic_vector(15 downto 0);\nsignal\ta5_wdat8,a5_rd,a5_vd\t:std_logic_vector(63 downto 0);\n' + SDP)],
 # the 16 read cache blocks of 128 words in two 2Kx8 RAMs: the block's number is the upper address
 # "3downto" is no VHDL: a number and a word need a space between them
 ('rtl/memory/cachecont.vhd', 'cachecont_a5.vhd'): [(1, a, b) for a, b in FE] + [
  (2, "awidth-3downto 6", "awidth-3 downto 6"),
  (1, "\t\tBRcache0h:CACHEMEMN generic map(brsize,8)port map(ramaddrrc(brsize-1 downto 0),b_addr(brsize-1 downto 0),rclk,sclk,brwdath,b_wdatm(15 downto 8),brwr(i),brwrb(i)(1) and ram_ce,open,brdath(i));\n", ''),
  (1, "\t\tBRcache0l:CACHEMEMN generic map(brsize,8)port map(ramaddrrc(brsize-1 downto 0),b_addr(brsize-1 downto 0),rclk,sclk,brwdatl,b_wdatm(7 downto 0),brwr(i),brwrb(i)(0) and ram_ce,open,brdatl(i));\n\tend generate;\n",
      '''	end generate;

	br_addrf<=ieee.std_logic_arith.conv_std_logic_vector(brcache_sel,4) & ramaddrrc(brsize-1 downto 0);
	br_addrh<=ieee.std_logic_arith.conv_std_logic_vector(bcreadno,4) & b_addr(brsize-1 downto 0);
	br_wef<=ramde when RAM_STATE=ST_BREAD else '0';
	process(brwrb,ram_ce)
	variable tmp	:std_logic_vector(1 downto 0);
	begin
		tmp:="00";
		for i in 0 to brblocks-1 loop
			tmp:=tmp or brwrb(i);
		end loop;
		br_weh(1)<=tmp(1) and ram_ce;
		br_weh(0)<=tmp(0) and ram_ce;
	end process;
	BRcacheh:x68k_tdp_half generic map(AW=>brsize+4,DW=>8) port map(clk_f=>rclk,addr_f=>br_addrf,d_f=>brwdath,we_f=>br_wef,q_f=>open,
		clk_h=>sclk,addr_h=>br_addrh,d_h=>b_wdatm(15 downto 8),we_h=>br_weh(1),q_h=>br_q(15 downto 8));
	BRcachel:x68k_tdp_half generic map(AW=>brsize+4,DW=>8) port map(clk_f=>rclk,addr_f=>br_addrf,d_f=>brwdatl,we_f=>br_wef,q_f=>open,
		clk_h=>sclk,addr_h=>br_addrh,d_h=>b_wdatm(7 downto 0),we_h=>br_weh(0),q_h=>br_q(7 downto 0));
'''),
  (1, "\tprocess(brdath,brdatl,braddr,b_addr)begin\n", "\tprocess(br_q,braddr,b_addr)begin\n"),
  (1, "b_rdatb<=brdath(i) & brdatl(i);", "b_rdatb<=br_q;"),
  (1, "signal\tbrdath\t:brdat_t;\nsignal\tbrdatl\t:brdat_t;\n",
      "signal\tbr_addrf,br_addrh\t:std_logic_vector(brsize+3 downto 0);\nsignal\tbr_wef\t:std_logic;\n"
      "signal\tbr_weh\t:std_logic_vector(1 downto 0);\nsignal\tbr_q\t:std_logic_vector(15 downto 0);\n" + HALF)],
 # the 40 MHz clock sampled as data (srclk) becomes a toggle register's change: one count for each 40 MHz clock
 ('rtl/memory/cacheext.vhd', 'cacheext_a5.vhd'): [
  (1, "signal\tsrclk\t:std_logic;\nsignal\tlrclk\t:std_logic;\n",
      "signal\ttick\t:std_logic;\ncomponent x68k_half_phase is\nport(\n\tclk_f\t:in std_logic;\n\tclk_h\t:in std_logic;\n\tph\t\t:out std_logic\n);\nend component;\n"),
  (1, "\t\t\t\tsrclk<='1';\n\t\t\t\tlrclk<='1';\n", ''),
  (1, "\t\t\t\tsrclk<=rclk;\n\t\t\t\tlrclk<=srclk;\n", ''),
  (1, "elsif(lrclk='0' and srclk='1')then", "elsif(tick='1')then"),
  (1, "\tgen_cdc: if cdcfilt/=0 generate\n", "\tgen_cdc: if cdcfilt/=0 generate\n\t\tphase\t:x68k_half_phase port map(clk_f=>wclk,clk_h=>rclk,ph=>tick);\n"),
  (1, "\tgen_seq: if cdcfilt=0 generate\n", "\tgen_seq: if cdcfilt=0 generate\n\t\ttick<='1';\n")],
 # 200 us before the first command; the data bus from registers with an enable of their own
 ('rtl/memory/SDRAMC.vhd', 'SDRAMC_a5.vhd'): [
  (1, 'constant INITTIMERCNT : integer :=1000;', 'constant INITTIMERCNT : integer :=16000;'),
  (1, "signal\tMDATA        : std_logic_vector(15 downto 0);\n",
      "signal\tdq_o         : std_logic_vector(15 downto 0);\nsignal\tdq_oe        : std_logic := '0';\n"),
  (1, "\t\t\tMDATA <=(others=>'Z');\n", "\t\t\tdq_o  <=wrdat;\n\t\t\tdq_oe <='0';\n"),
  (2, "\t\t\t\t\t\t\tMDATA<=wrdat;\n", "\t\t\t\t\t\t\tdq_oe<='1';\n"),
  (1, "\tPMEMDAT   <= MDATA;\n", "\tPMEMDAT   <= dq_o when dq_oe='1' else (others=>'Z');\n")],
 # bitwidth has the range of its port (fmdem's bitlen): int0 to int3, all it ever takes, end there too. "usel" had two
 # equal drivers, US and uselb, which is US
 ('rtl/FDC/FDCs.vhd', 'FDCs_a5.vhd'): [
  (1, "signal\tbitwidth\t:integer range 0 to maxbwidth*2;", "signal\tbitwidth\t:integer range 0 to maxbwidth;"),
  (1, "\tuselb<=US;\n\tusel<=uselb;\n", "\tuselb<=US;\n")],
 ('rtl/FDC_xdf/seekcont.vhd', 'seekcont_a5.vhd'): [
  (1, "\t\t\t\t\ttdo(3)<=tdi(3);\n\t\t\t\tend case;\n", "\t\t\t\t\ttdo(3)<=tdi(3);\n\t\t\t\twhen others =>\n\t\t\t\t\tnull;\n\t\t\t\tend case;\n")],
 ('rtl/diskemu_xdf/fdc_calclba.vhd', 'fdc_calclba_a5.vhd'): [
  (1, "\tlba(11 downto 0)<=addr(20 downto 9);\n", "\tlba(11 downto 0)<=addr(20 downto 9);\n\tlba(31 downto 12)<=(others=>'0');\n")],
 # signals, not expressions, on the ports of Verilog modules; a clock enable inside its clock's edge; no inner tristate
 ('rtl/X68K_top.vhd', 'X68K_top_a5.vhd'): [
  (1, "begin\n\t-- pllrst<=not pwr_rstn;\n",
      "signal\ta5_mpu_rst,a5_mpu_phi1,a5_mpu_phi2,a5_mpu_vpan,a5_tv_rd,a5_opm_rst\t:std_logic;\nbegin\n"
      "\ta5_mpu_rst<=not cpu_rstn;\n\ta5_mpu_phi1<=not dma_bconte and mpu_cep;\n\ta5_mpu_phi2<=not dma_bconte and mpu_cen;\n"
      "\ta5_mpu_vpan<=not (mpu_fc(0) and mpu_fc(1) and mpu_fc(2));\n\ta5_tv_rd<=ram_rd and tv_is_tvram;\n\ta5_opm_rst<=not srstn;\n"
      "\t-- pllrst<=not pwr_rstn;\n"),
  (1, "\t\textReset => not cpu_rstn,\n\t\tpwrUp    => not cpu_rstn,\n\t\tenPhi1   => not dma_bconte and mpu_cep,\n\t\tenPhi2   => not dma_bconte and mpu_cen,\n",
      "\t\textReset => a5_mpu_rst,\n\t\tpwrUp    => a5_mpu_rst,\n\t\tenPhi1   => a5_mpu_phi1,\n\t\tenPhi2   => a5_mpu_phi2,\n"),
  (1, "\t\tVPAn     => not (mpu_fc(0) and mpu_fc(1) and mpu_fc(2)),\n", "\t\tVPAn     => a5_mpu_vpan,\n"),
  (1, "\t\tcpu_rd            => ram_rd and tv_is_tvram,\n", "\t\tcpu_rd            => a5_tv_rd,\n"),
  (1, "\t\trst      => not srstn,\n\t\tclk      => sysclk,\n\t\tcen      => opm_ce(0),\n", "\t\trst      => a5_opm_rst,\n\t\tclk      => sysclk,\n\t\tcen      => opm_ce(0),\n"),
  (1, "\tpStrA<=ppi_pcho(0) when ppi_pchoe='1' else 'Z';\n\tpStrB<=ppi_pcho(1) when ppi_pchoe='1' else 'Z';\n",
      "\tpStrA<=ppi_pcho(0) when ppi_pchoe='1' else '1';\n\tpStrB<=ppi_pcho(1) when ppi_pchoe='1' else '1';\n")],
}

# X68K_top's three processes with a clock enable in the edge's own condition: the enable moves into an inner if
def nest(t, cond, edge, ce):
	i = t.find(cond)
	if i < 0 or t.find(cond, i + 1) >= 0:
		return None
	j = t.index('\n\tend process;', i)
	k = t.rindex('\t\tend if;', i, j)
	return t[:i] + '\t\telsif(%s)then\n\t\t\tif(%s)then\n' % (edge, ce) + t[i + len(cond):k] + '\t\t\tend if;\n' + t[k:]
TOP = [("\t\telsif(sysclk' event and sysclk='1' and sys_ce = '1')then\n\t\t\tif(tpal_cs", 'rising_edge(sysclk)', "sys_ce = '1'"),
       ("\t\telsif(sndclk' event and sndclk='1' and opm_ce(0) = '1')then\n\t\t\tcase", 'rising_edge(sndclk)', "opm_ce(0) = '1'"),
       ("\t\telsif(sysclk' event and sysclk='1' and sys_ce = '1')then\n\t\t\tkb_clkin", 'rising_edge(sysclk)', "sys_ce = '1'")]

bad = 0
for (src, dst), edits in EDITS.items():
	t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
	for n, a, b in edits:
		if t.count(a) != n:
			print('FAIL %s: %d of %r, wanted %d' % (src, t.count(a), a, n)); bad = 1
		t = t.replace(a, b)
	if dst == 'X68K_top_a5.vhd':
		for cond, edge, ce in TOP:
			head = cond.rsplit('\n', 1)[0] + '\n'
			i = t.find(cond)
			if i < 0 or t.find(cond, i + 1) >= 0:
				print('FAIL %s: not one %r' % (src, cond)); bad = 1
				continue
			t = t[:i] + nest(t[i:], cond[:len(cond)], edge, ce).replace('then\n\t\t\tif(%s)then\n' % ce, 'then\n\t\t\tif(%s)then\n%s' % (ce, cond[len(head):]), 1)
	t = ''.join(c if ord(c) < 128 else '?' for c in t)
	t = '-- %s for the DE25-Nano: tb/de25/x68k_vhdl.py holds the edits and checks this copy\n' % src + t
	p = 'de25/rtl/' + dst
	if '--write' in sys.argv:
		open(p, 'w', newline='').write(t)
	ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
	print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok

# de25/rtl/x68k_ram_a5.sv's default words against rtl/diskemu/sramdefault.hex
want = {}
for l in open('rtl/diskemu/sramdefault.hex'):
	l = l.strip()
	if l[7:9] == '00' and int(l[9:9 + 2 * int(l[1:3], 16)], 16):
		want[int(l[3:7], 16)] = int(l[9:9 + 2 * int(l[1:3], 16)], 16)
have = {int(a, 16): int(v, 16) for a, v in re.findall(r"13'h(\w+): sram_default = 16'h(\w+);", open('de25/rtl/x68k_ram_a5.sv').read())}
ok = want == have and len(want) > 0
print('%s x68k_ram_a5.sv: %d default words as sramdefault.hex' % ('ok  ' if ok else 'FAIL', len(have))); bad |= not ok
print('FAILED: x68k_vhdl' if bad else 'PASSED: x68k_vhdl, %d copies' % len(EDITS))
sys.exit(bad)
