#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files, as edits: each de25/rtl/*_a5.vhd must be its original with exactly the
# replacements below, and LF line ends (de25/NOTES.md, "VHDL copies"). VHDL has no preprocessor, so the DE10 build keeps
# the originals. An edit is (count, old, new) or (count, old, new, from, to): only between those two texts, each unique.
# usage: tb/de25/pc88_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

MAIN = 'case clkcount is\n\t\t\t\twhen 0 =>\n'               # the main process; the capture process is CAPT
CAPT = '\tSUBRDAT<=SUBRDAT0 when SUBRSEL='
END = '\tprocess(memclk)begin\n\t\tif(memclk\' event and memclk=\'1\')then\n\t\t\tPMEMCKE'
def slot(n): return '\t\t\t\twhen %s =>\n' % n
def pin(name, val, tabs='\t\t'): return '\t\t\t\t\t\t%s%s<=\'%s\';\n' % (name, tabs, val)
PALL_CMD = pin('MEMCS_N', 0) + pin('MEMRAS_N', 0) + pin('MEMCAS_N', 1) + pin('MEMWE_N', 0)
NOP_CMD = pin('MEMCS_N', 1) + pin('MEMRAS_N', 1) + pin('MEMCAS_N', 1) + pin('MEMWE_N', 1)
DQM_BA = pin('MEMUDQ', 1) + pin('MEMLDQ', 1) + pin('MEMBA1', 0) + pin('MEMBA0', 0)
A_ALL = "\t\t\t\t\t\tMEMADR\t\t<=(others=>'1');\n"
A_NOP = "\t\t\t\t\t\tMEMADR(10 downto 0)\t<=(others=>'0');\n\t\t\t\t\t\tMEMADR(12 downto 11)\t<=\"11\";\n"
CKE = "\t\t\t\t\t\tMEMCKE\t\t<='1';\t--%s\n"

SDRAM = [
 # --- the pins: one output register, and an input register that loads every clock (NOTES.md, "SDRAM", edit e)
 (1, 'signal\tSTATE,lSTATE\t:state_t;\n', 'signal\tSTATE,lSTATE\t:state_t\t:=ST_INITPALL;\n'),
 (1, "signal\tMEMCKE\t\t:STD_LOGIC;", "signal\tMEMCKE\t\t:STD_LOGIC\t:='0';"),
 (1, "signal\tMEMCS_N\t\t:STD_LOGIC;", "signal\tMEMCS_N\t\t:STD_LOGIC\t:='1';"),
 (1, "signal\tMEMDATOE\t:STD_LOGIC;\n", "signal\tMEMDATOE\t:STD_LOGIC\t:='0';\n"
     "signal\tdq_i\t\t:std_logic_vector(15 downto 0);\t--the input register, in the I/O cells\n"
     "signal\trstn_s\t\t:std_logic\t:='0';\t--rstn on memclk: no asynchronous set or clear at the pins\n"),
 (1, "\tprocess(memclk,rstn)begin\n\t\tif(rstn='0')then\n\t\t\tMEMCKE\t\t<='0';\n",
     "\tprocess(memclk)begin\n\t\tif(memclk' event and memclk='1')then\n\t\t\trstn_s<=rstn;\n\t\tend if;\n\tend process;\n\n"
     "\tprocess(memclk)begin\n\t\tif(memclk' event and memclk='1')then\n\t\tif(rstn_s='0')then\n\t\t\tMEMCKE\t\t<='0';\n"),
 (1, "\t\telsif(memclk' event and memclk='1')then\n--\t\t\tif(lCPUWR(0)='0' and CPUWR='1')then\n",
     "\t\telse\n\t\t\t--every pin register gets a value on every clock: an enable keeps it out of the I/O cell\n"
     "\t\t\tMEMCKE\t\t<='1';\n\t\t\tMEMCS_N\t\t<='1';\n\t\t\tMEMRAS_N\t<='1';\n\t\t\tMEMCAS_N\t<='1';\n\t\t\tMEMWE_N\t\t<='1';\n"
     "\t\t\tMEMUDQ\t\t<='1';\n\t\t\tMEMLDQ\t\t<='1';\n\t\t\tMEMBA1\t\t<='0';\n\t\t\tMEMBA0\t\t<='0';\n"
     "\t\t\tMEMADR\t\t<=\"1100000000000\";\n\t\t\tMEMDATOE\t<='0';\n\t\t\tMEMDAT\t\t<=x\"00\" & CPUWDATb;\n"
     "--\t\t\tif(lCPUWR(0)='0' and CPUWR='1')then\n"),
 (1, "\t\t\tlSTATE<=STATE;\n\t\tend if;\n\tend process;\n", "\t\t\tlSTATE<=STATE;\n\t\tend if;\n\t\tend if;\n\tend process;\n"),
 (29, 'PMEMDAT', 'dq_i', CAPT, END),
 (1, '''	process(memclk)begin
		if(memclk' event and memclk='1')then
			PMEMCKE		<=MEMCKE;
			PMEMCS_N		<=MEMCS_N;
			PMEMRAS_N	<=MEMRAS_N;
			PMEMCAS_N	<=MEMCAS_N;
			PMEMWE_N		<=MEMWE_N;
			PMEMUDQ		<=MEMUDQ;
			PMEMLDQ		<=MEMLDQ;
			PMEMBA1		<=MEMBA1;
			PMEMBA0		<=MEMBA0;
			PMEMADR		<=MEMADR;
			if(MEMDATOE='1')then
				PMEMDAT		<=MEMDAT;
			else
				PMEMDAT		<=(others=>'Z');
			end if;
		end if;
	end process;
''', '''	PMEMCKE		<=MEMCKE;
	PMEMCS_N	<=MEMCS_N;
	PMEMRAS_N	<=MEMRAS_N;
	PMEMCAS_N	<=MEMCAS_N;
	PMEMWE_N	<=MEMWE_N;
	PMEMUDQ		<=MEMUDQ;
	PMEMLDQ		<=MEMLDQ;
	PMEMBA1		<=MEMBA1;
	PMEMBA0		<=MEMBA0;
	PMEMADR		<=MEMADR;
	PMEMDAT		<=MEMDAT when MEMDATOE='1' else (others=>'Z');

	process(memclk)begin
		if(memclk' event and memclk='1')then
			dq_i<=PMEMDAT;
		end if;
	end process;
'''),
 # --- single writes: PRECHARGE in slot 4, not 3 (tRAS, tWR; edit a)
 (1, CKE % 'Precharge all' + PALL_CMD + DQM_BA + A_NOP.replace("'0'", "'1'"), CKE % 'nop: DQM ends the burst' + NOP_CMD + DQM_BA + A_NOP, slot(3), slot(4)),
 (1, 'ST_SNDWRITE =>\t--write abort and all bank precharge\n', 'ST_SNDWRITE =>\n', slot(3), slot(4)),
 (1, 'when ST_READ | ST_SUBREAD |ST_FDEREAD | ST_FECREAD | ST_SNDREAD =>\n',
     'when ST_READ | ST_SUBREAD |ST_FDEREAD | ST_FECREAD | ST_SNDREAD |\n'
     '\t\t\t\t\t\tST_WRITE | ST_SUBWRITE | ST_FDEWRITE | ST_FECWRITE | ST_SNDWRITE =>\n', slot(4), slot(6)),
 # --- a graphic write drives the bus with its WRITE, not a clock before it (edit d)
 (1, "\t\t\t\t\t\tMEMDATOE\t<='1';\n", "\t\t\t\t\t\tMEMDATOE\t<='0';\n", slot(6), slot(7)),
 # --- graphic writes and window 2 writes: PRECHARGE in slot 10, not 9 (tWR; edit b)
 (2, CKE % 'Precharge all' + PALL_CMD + DQM_BA + A_ALL, CKE % 'nop: DQM ends the burst' + NOP_CMD + DQM_BA + A_NOP, slot(9), slot(10)),
 (1, 'when ST_SUBREAD | ST_READ2 | ST_VREAD2 =>\n', 'when ST_SUBREAD | ST_READ2 | ST_VREAD2 | ST_VWRITE | ST_SUBWRITE =>\n', slot(10), slot(11)),
]

# --- edit c: a REFRESH in slot 6 leaves 79.06 ns to slot 12, and tRFC is 80. After one, window 3 runs a clock late for a video
# read (its data in slots 0 and 1) and sends no second REFRESH; the arbitration and REFCNT stay as they are (NOTES.md, "SDRAM").
SDRAM += [
 (1, "signal\tdq_i\t\t:std_logic_vector(15 downto 0);", "signal\tVIDLATE\t\t:std_logic;\t--slot 6 sent a REFRESH: window 3 runs a clock late\n"
     "signal\tVIDW2\t\t:std_logic;\t--a late video read: its 2nd word is due in slot 1\nsignal\tdq_i\t\t:std_logic_vector(15 downto 0);"),
 (1, "\t\t\tVREAD2W1\t<='0';\n", "\t\t\tVREAD2W1\t<='0';\n\t\t\tVIDLATE\t\t<='0';\n\t\t\tVIDW2\t\t<='0';\n"),
 (1, "\t\t\tif(lVIDRD=\"01\" and VIDRD='1')then\n",
     "\t\t\tif(clkcount=0 and lSTATE=ST_VIDREAD and VIDLATE='1')then\n\t\t\t\tVIDW2<='1';\n"
     "\t\t\telsif(clkcount=1 and VIDW2='1')then\n\t\t\t\tVIDW2<='0';\n\t\t\t\tVIDWAITb<='0';\n\t\t\tend if;\n"
     "\t\t\tif(lVIDRD=\"01\" and VIDRD='1')then\n"),
 (1, "\t\t\t\t\tif(lSTATE=ST_VIDREAD)then\n\t\t\t\t\t\tVIDWAITb<='0';\n",
     "\t\t\t\t\tif(lSTATE=ST_VIDREAD and VIDLATE='0')then\n\t\t\t\t\t\tVIDWAITb<='0';\n"),
 (1, "\t\t\t\t\tif(STATE=ST_VWRITE)then\n", "\t\t\t\t\tVIDLATE<='0';\n\t\t\t\t\tif(STATE=ST_VWRITE)then\n", slot(6), slot(7)),
 (2, CKE % 'Auto refresh', CKE % 'Auto refresh' + "\t\t\t\t\t\tVIDLATE\t\t<='1';\n", slot(6), slot(7)),
 (1, "\t\t\t\tend case;\n\t\t\t\tif(clkcount=18)then\n", """\t\t\t\tend case;
				if(VIDLATE='1' and clkcount>=12 and clkcount<=17)then
					MEMCS_N		<='1';	--nop
					MEMRAS_N	<='1';
					MEMCAS_N	<='1';
					MEMWE_N		<='1';
					MEMUDQ		<='1';
					MEMLDQ		<='1';
					MEMBA1		<=VIDADRb(AWIDTH-1);
					MEMBA0		<=VIDADRb(AWIDTH-2);
					MEMADR		<="1100000000000";
					if(STATE=ST_VIDREAD)then
						case clkcount is
						when 13 =>		--Bank active
							MEMCS_N		<='0';
							MEMRAS_N	<='0';
							MEMADR		<=VIDADRb(AWIDTH-3 downto CAWIDTH);
						when 15 =>		--Read
							MEMCS_N		<='0';
							MEMCAS_N	<='0';
							MEMUDQ		<='0';
							MEMLDQ		<='0';
							MEMADR		<="000" & VIDADRb(9 downto 0);
						when 16 =>		--Read(cont.)
							MEMLDQ		<='0';
							MEMADR		<=(others=>'0');
						when 17 =>		--precharge all banks
							MEMCS_N		<='0';
							MEMRAS_N	<='0';
							MEMWE_N		<='0';
							MEMADR		<=(others=>'1');
						when others =>
						end case;
					end if;
				end if;
				if(clkcount=18)then
"""),
 (1, "\t\t\t\tif(lSTATE=ST_VIDREAD)then\n\t\t\t\t\tVIDDAT2<=dq_i(7 downto 0);\n\t\t\t\tend if;\n",
     "\t\t\t\tif(lSTATE=ST_VIDREAD and VIDLATE='0')then\n\t\t\t\t\tVIDDAT2<=dq_i(7 downto 0);\n"
     "\t\t\t\telsif(lSTATE=ST_VIDREAD)then\n\t\t\t\t\tVIDDAT0<=dq_i(7 downto 0);\n\t\t\t\t\tVIDDAT1<=dq_i(15 downto 8);\n\t\t\t\tend if;\n"
     "\t\t\twhen 1 =>\n\t\t\t\tif(VIDW2='1')then\n\t\t\t\t\tVIDDAT2<=dq_i(7 downto 0);\n\t\t\t\tend if;\n"),
 (1, "\t\t\t\tif(STATE=ST_VIDREAD)then\n\t\t\t\t\tVIDDAT0<=", "\t\t\t\tif(STATE=ST_VIDREAD and VIDLATE='0')then\n\t\t\t\t\tVIDDAT0<="),
]

EDITS = {
 ('rtl/sdramcde0cvDEMU2.vhd', 'sdramcde0cvDEMU2_a5.vhd'): SDRAM,
 # CHARCNT reaches 80 for a clock at the end of a row, outside its range, and Quartus Prime Pro folds CHARCNT<80 to true
 ('rtl/VIDEO/TRAMCONV.vhd', 'TRAMCONV_a5.vhd'): [
  (1, 'signal\tCHARCNT\t:integer range 0 to LINECHARS-1;\n', 'signal\tCHARCNT\t:integer range 0 to 127;\n')],
 # no tri-state inside the chip: D is an input, and the released bus reads as its idle level, which every user masks
 ('rtl/CPU/T80/T80a_ce.vhd', 'T80a_ce_a5.vhd'): [
  (1, 'D\t\t\t: inout std_logic_vector(7 downto 0);\n\t\t-- CPU write data before the bidirectional bus.\n',
      'D\t\t\t: in std_logic_vector(7 downto 0);\n\t\t-- CPU write data.\n'),
  (5, " when BUSAK_n_i = '1' else 'Z';", " when BUSAK_n_i = '1' else '1';"),
  (1, "\tA <= A_i when BUSAK_n_i = '1' else (others => 'Z');\n", "\tA <= A_i when BUSAK_n_i = '1' else (others => '1');\n"),
  (1, "\tD <= DO when Write = '1' and BUSAK_n_i = '1' else (others => 'Z');\n", '')],
 ('rtl/SUBunit/SUBunitsMiSTer.vhd', 'SUBunitsMiSTer_a5.vhd'): [
  (1, 'D           : inout std_logic_vector(7 downto 0);', 'D           : in std_logic_vector(7 downto 0);'),
  (1, "\t\t\t\t(others=>'1') when IORQn='0' and RDn='0' else\n\t\t\t\t(others=>'Z');\n", "\t\t\t\t(others=>'1');\n")],
 ('rtl/PC88MiSTer.vhd', 'PC88MiSTer_a5.vhd'): [
  (1, 'D           : inout std_logic_vector(7 downto 0);', 'D           : in std_logic_vector(7 downto 0);'),
  (1, "\t\t\t\t(others=>'1') when IORQ_n='0' and RD_n='0' else\n\t\t\t\t(others=>'Z');\n", "\t\t\t\t(others=>'1');\n"),
  (1, 'pJoyA\t\t: inout std_logic_vector( 5 downto 0);', 'pJoyA\t\t: in std_logic_vector( 5 downto 0);'),
  (1, 'pJoyB\t\t: inout std_logic_vector( 5 downto 0);', 'pJoyB\t\t: in std_logic_vector( 5 downto 0);'),
  (1, "\tpJoyA<=(others=>'Z');\n\tpJoyB<=(others=>'Z');\n", ''),
  # one formal, one actual (Error 17821)
  (1, 'signal EROMSEL0 ', 'signal EROMSEL :std_logic_vector(1 downto 0);\nsignal EROMSEL0 '),
  (1, '\tP32_ROM4SEL(1)\t=>EROMSEL1,\n\tP32_ROM4SEL(0)\t=>EROMSEL0,\n', '\tP32_ROM4SEL\t=>EROMSEL,\n'),
  (1, '\tsrstna<=plllocked;', '\tEROMSEL<=EROMSEL1 & EROMSEL0;\n\tsrstna<=plllocked;')],
 ('rtl/FDC/fdcport.vhd', 'fdcport_a5.vhd'): [
  (1, 'signal\tha0\t\t\t\t:std_logic_vector(0 downto 0);\n',
      'signal\tha0\t\t\t\t:std_logic_vector(0 downto 0);\nsignal\ta0v\t\t\t\t:std_logic_vector(0 downto 0);\n'),
  (1, "begin\n\tacc_rd<=", "begin\n\ta0v(0)<=A0;\n\tacc_rd<="),
  (1, '\t\tadr(0)\t=>A0,\n', '\t\tadr\t\t=>a0v,\n')],
 # nothing drives it: 0, as Quartus 17 takes it
 ('rtl/diskemu_mister/diskemu_mister.vhd', 'diskemu_mister_a5.vhd'): [
  (1, 'signal\tsasi_syncreq:std_logic;\n', "signal\tsasi_syncreq:std_logic\t:='0';\n")],
 # a generic, or a sum, as a case choice is not locally static: the same tests as an if
 ('rtl/INTCONTS.vhd', 'INTCONTS_a5.vhd'): [
  (1, '\t\t\t\tcase ADR is\n\t\t\t\twhen CNTADR =>\n', '\t\t\t\tif(ADR=CNTADR)then\n'),
  (1, '\t\t\t\twhen MSKADR =>\n', '\t\t\t\telsif(ADR=MSKADR)then\n'),
  (1, ' and INTmsk);\n\t\t\t\twhen others =>\n\t\t\t\tend case;\n', ' and INTmsk);\n\t\t\t\tend if;\n')],
 ('rtl/KANJIROM.vhd', 'KANJIROM_a5.vhd'): [
  (1, '\t\t\t\tcase ADR is\n\t\t\t\twhen BASEADR =>\n', '\t\t\t\tif(ADR=BASEADR)then\n'),
  (1, '\t\t\t\twhen BASEADR+x"01" =>\n', '\t\t\t\telsif(ADR=BASEADR+x"01")then\n'),
  (1, '\t\t\t\twhen others=>\n\t\t\t\tend case;\n', '\t\t\t\tend if;\n')],
 ('rtl/VIDEO/CRTCREGS.vhd', 'CRTCREGS_a5.vhd'): [
  (1, '\t\t\t\tcase ADR is\n\t\t\t\twhen CMDADR =>\n', '\t\t\t\tif(ADR=CMDADR)then\n'),
  (1, '\t\t\t\twhen DATADR=>\n', '\t\t\t\telsif(ADR=DATADR)then\n'),
  (1, '\t\t\t\twhen others =>\n\t\t\t\tend case;\n\t\t\tend if;\n\t\t\tlWRn<=IOWRn;\n', '\t\t\t\tend if;\n\t\t\tend if;\n\t\t\tlWRn<=IOWRn;\n')],
 # the port it drives ends at maxbwidth, and so do the four inputs it is taken from
 ('rtl/FDC/FDCs.vhd', 'FDCs_a5.vhd'): [
  (1, 'signal\tbitwidth\t:integer range 0 to maxbwidth*2;\n', 'signal\tbitwidth\t:integer range 0 to maxbwidth;\n')],
 # a case over std_logic_vector needs `others`
 ('rtl/FDC/seekcont.vhd', 'seekcont_a5.vhd'): [
  (1, '\t\t\t\twhen "11" =>\n\t\t\t\t\tinipend(3)<=inireq;\n', '\t\t\t\twhen others =>\n\t\t\t\t\tinipend(3)<=inireq;\n')],
}

def once(t, mark, f):
    if t.count(mark) != 1: sys.exit('%s: %d of the mark %r' % (f, t.count(mark), mark))
    return t.index(mark)
def make(src, edits):
    t = open(src, encoding='latin1', newline='').read().replace('\r\n', '\n')
    for e in edits:
        n, old, new = e[:3]
        a, b = 0, len(t)
        if len(e) > 3:
            a = once(t, e[3], src); b = once(t, e[4], src)
        c = t[a:b].count(old)
        if c != n: sys.exit('%s: %d of %r, not %d' % (src, c, old[:200], n))
        t = t[:a] + t[a:b].replace(old, new) + t[b:]
    return t
bad = 0
for (src, dst), edits in EDITS.items():
    text = ('-- The DE25-Nano copy of %s, made by tb/de25/pc88_vhdl.py: do not edit it here\n' % src) + make(src, edits)
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv: open(p, 'w', encoding='latin1', newline='').write(text)
    same = os.path.exists(p) and open(p, encoding='latin1', newline='').read() == text
    bad += not same
    print('%s %s = %s with %d edits' % ('ok  ' if same else 'FAIL', p, src, len(edits)))
print('FAILED: pc88_vhdl' if bad else 'PASSED: pc88_vhdl')
sys.exit(1 if bad else 0)
