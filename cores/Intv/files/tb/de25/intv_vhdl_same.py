#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of five upstream VHDL files (VHDL has no conditional text): each de25/rtl/*_a5.vhd must be its
# original with exactly the replacements below, and each original must be upstream's. The reasons are in
# de25/NOTES.md, "The VHDL copies". python3 and git only.
# usage: tb/de25/intv_vhdl_same.py [--write] [BASE]   (--write makes the copies again; BASE default 808bbcb)
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
args = [a for a in sys.argv[1:] if a != '--write']
WRITE, BASE = '--write' in sys.argv, args[0] if args else '808bbcb'
bad = edits = 0


def fail(msg):
    global bad
    bad += 1
    print('FAIL ' + msg)


class F:
    def __init__(s, src, dst, what):
        s.src, s.dst = src, dst
        with open(src, encoding='utf-8', newline='') as fh:
            s.t = fh.read()
        up = subprocess.run(['git', 'show', '%s:%s' % (BASE, src)], stdout=subprocess.PIPE, check=True).stdout
        if up.decode('utf-8') != s.t:
            fail('%s is not %s\'s text' % (src, BASE))
        s.head = '-- %s: %s for Quartus Prime Pro (the DE25-Nano build).\n-- %s\n' % (dst, src, what)

    def r(s, a, b, n=1):                 # every one of the N places that read A reads B
        global edits
        if s.t.count(a) != n:
            sys.exit('FAIL %s: %d of %r, wanted %d' % (s.src, s.t.count(a), a[:80], n))
        s.t = s.t.replace(a, b)
        edits += 1

    def cut(s, a, b, new=''):            # the text from A to the end of the next B becomes NEW
        global edits
        if s.t.count(a) != 1 or b not in s.t[s.t.index(a):]:
            sys.exit('FAIL %s: %r is not there once' % (s.src, a[:80]))
        i = s.t.index(a)
        s.t = s.t[:i] + new + s.t[s.t.index(b, i) + len(b):]
        edits += 1

    def save(s):
        if WRITE:
            with open(s.dst, 'w', encoding='utf-8', newline='') as fh:
                fh.write(s.head + s.t)
        with open(s.dst, encoding='utf-8', newline='') as fh:
            if fh.read() != s.head + s.t:
                fail('%s is not %s with the edits here' % (s.dst, s.src))
            else:
                print('ok   %s' % s.dst)


W='The changes and their reasons: de25/NOTES.md, "The VHDL copies"; tb/de25/intv_vhdl_same.py checks them.'

# ---- base_pack
f=F('rtl/base/base_pack.vhd','de25/rtl/base_pack_a5.vhd',W)
f.cut('  PROCEDURE wure (\n','RETURN natural;\n  \n','')
f.r('''  BEGIN
--pragma synthesis_off
    IF 1=1 THEN
      FOR I IN v'range LOOP
        r:=r OR v(I);
      END LOOP;
      RETURN r;
    ELSE
--pragma synthesis_on
''','  BEGIN\n')
f.r('''  BEGIN
--pragma synthesis_off
    IF 1=1 THEN
      FOR I IN v'range LOOP
        r:=r AND v(I);
      END LOOP;
      RETURN r;
    ELSE
--pragma synthesis_on
''','  BEGIN\n')
f.r('--pragma synthesis_off\n    END IF;\n--pragma synthesis_on    \n','')
f.r('--pragma synthesis_off\n    END IF;\n--pragma synthesis_on\n','')
f.r("    VARIABLE r : std_logic := '0';\n",''); f.r("    VARIABLE r : std_logic := '1';\n",'')
f.cut('  -- Wait Until Rising Edge\n  PROCEDURE wure(','END FUNCTION To_Natural;\n\n  --------------------------------------\n')
f.save()

# ---- cp1610
f=F('rtl/intv/cp1610.vhd','de25/rtl/cp1610_a5.vhd',W)
f.r('USE std.textio.ALL;\n\n','')
f.r('  FILE fil : text OPEN write_mode IS "trace.log";\n','')
f.cut('  SUBTYPE uv33 IS','string(1 TO 4);\n')
f.cut('  --pragma synthesis_off\n','--pragma synthesis_on\n')
f.save()

# ---- ivoice
f=F('rtl/intv/ivoice.vhd','de25/rtl/ivoice_a5.vhd',W)
f.cut('  TYPE arr_string8 IS','  SIGNAL optxt : string(1 TO 8);\n')
# a port and its actual need the same scalar range (VHDL-93, 1.1.1.2); intv.vhd's signal is uint9
f.r('    divi     : in  natural;   -- 358 ... 400\n','    divi     : in  uint9;     -- 358 ... 400\n')
f.r('            optxt<=OP_TXT(to_integer(inst_v(3 DOWNTO 0)));\n','')
f.r('    ampl(exp+4 DOWNTO exp):=a(4 DOWNTO 0);\n','    ampl:=shift_left(resize(a(4 DOWNTO 0),12),exp);\n')
f.r('''      romd_v:=romd(7+to_integer(pc(2 DOWNTO 0)) DOWNTO
                     to_integer(pc(2 DOWNTO 0)));
      fifod_v:=fifod(7+fifoptr DOWNTO fifoptr);
''','''      romd_v:=resize(shift_right(romd,to_integer(pc(2 DOWNTO 0))),8);
      fifod_v:=resize(shift_right(fifod,fifoptr),8);
''')
f.r('''                tmp_v:=x"0000";
                tmp_v(7+micro.shi DOWNTO micro.shi):=code_v;
''','''                tmp_v:=shift_left(resize(code_v,16),micro.shi);
''')
def proc(e): return '  PROCESS (clksys) IS\n  BEGIN\n    IF rising_edge(clksys) THEN\n      %s;\n    END IF;\n  END PROCESS;\n'%e
for e in ('rom_dr<=ROMVOICE(rom_a MOD 2048)','istart<=CODE_INDEX(index_a)','micro<=MICROCODE(index)','reg_dr<=regs(reg_a)','reg_coef<=QTABLE(to_integer(qreg))'):
    f.r('  '+e+' WHEN rising_edge(clksys);\n',proc(e))
f.save()

# ---- jlp
f=F('rtl/intv/jlp.vhd','de25/rtl/jlp_a5.vhd',W)
f.r('''  SHARED VARIABLE jlpram : arr_uv16(0 TO 8191); -- JLP RAM
  ATTRIBUTE ramstyle : string;
  ATTRIBUTE ramstyle OF jlpram : VARIABLE IS "no_rw_check";
''','')
f.r('''  SHARED VARIABLE secbuf_lo, secbuf_hi : arr_uv8(0 TO 255);
  ATTRIBUTE ramstyle OF secbuf_lo : VARIABLE IS "no_rw_check";
  ATTRIBUTE ramstyle OF secbuf_hi : VARIABLE IS "no_rw_check";
''','''  SIGNAL sec_wr_lo, sec_wr_hi : std_logic;
  SIGNAL fdr_q, drm_q, buf_dr_q : std_logic_vector(15 DOWNTO 0);
''')
f.cut('  RAM:PROCESS(clk,reset_na) IS\n','END PROCESS RAM2;\n','''  -- a true dual-port block RAM (de25/rtl/ram_a5.vhd): A is the flash machine's side, B the CPU's
  jlpram : ENTITY work.dpram
    GENERIC MAP (widthad_a => 13, width_a => 16)
    PORT MAP (
      clock_a       => clk,
      clock_b       => clk,
      address_a     => std_logic_vector(fad),
      data_a        => std_logic_vector(fdw),
      wren_a        => fwr,
      q_a           => fdr_q,
      address_b     => std_logic_vector(ad(12 DOWNTO 0)),
      data_b        => std_logic_vector(dw),
      wren_b        => wr,
      q_b           => drm_q);
  fdr <= unsigned(fdr_q);
  drm <= unsigned(drm_q);
''')
f.cut('  SectorBuf:PROCESS(clk) IS\n','END PROCESS SectorBuf2;\n','''  -- A is the host's side, B the flash machine's
  sec_wr_lo <= sd_buff_wr AND NOT sd_buff_addr(0);
  sec_wr_hi <= sd_buff_wr AND sd_buff_addr(0);

  secbuf_lo : ENTITY work.dpram
    GENERIC MAP (widthad_a => 8, width_a => 8)
    PORT MAP (
      clock_a       => clk,
      clock_b       => clk,
      address_a     => std_logic_vector(sd_buff_addr(8 DOWNTO 1)),
      data_a        => sd_buff_dout,
      wren_a        => sec_wr_lo,
      q_a           => sd_buff_din_t(7 DOWNTO 0),
      address_b     => std_logic_vector(buf_a),
      data_b        => std_logic_vector(buf_dw(7 DOWNTO 0)),
      wren_b        => buf_wr,
      q_b           => buf_dr_q(7 DOWNTO 0));

  secbuf_hi : ENTITY work.dpram
    GENERIC MAP (widthad_a => 8, width_a => 8)
    PORT MAP (
      clock_a       => clk,
      clock_b       => clk,
      address_a     => std_logic_vector(sd_buff_addr(8 DOWNTO 1)),
      data_a        => sd_buff_dout,
      wren_a        => sec_wr_hi,
      q_a           => sd_buff_din_t(15 DOWNTO 8),
      address_b     => std_logic_vector(buf_a),
      data_b        => std_logic_vector(buf_dw(15 DOWNTO 8)),
      wren_b        => buf_wr,
      q_b           => buf_dr_q(15 DOWNTO 8));
  buf_dr <= unsigned(buf_dr_q);
''')
# the sector number holds from the request to the host's answer
f.r('  SIGNAL mounted : std_logic;\n','  SIGNAL mounted : std_logic;\n  SIGNAL lba_held : std_logic; -- a request is up: sd_lba holds\n')
f.r("      buf_wr <= '0';\n\n      CASE state IS\n","      buf_wr <= '0';\n      lba_held <= '0';\n\n      CASE state IS\n")
for e,n in (('flash_row(15 DOWNTO 1) - FIRST_FLASH_ROW(15 DOWNTO 1)',2),('(flash_row(15 DOWNTO 3) & "00") + flash_cpt - FIRST_FLASH_ROW(15 DOWNTO 1)',1)):
    f.r('''          sd_lba<=x"0000_0000";
          sd_lba(14 DOWNTO 0) <= %s;
'''%e,'''          IF lba_held='0' THEN
            sd_lba<=x"0000_0000";
            sd_lba(14 DOWNTO 0) <= %s;
          END IF;
          lba_held <= '1';
'''%e,n)
f.save()

# ---- cart
f=F('rtl/intv/cart.vhd','de25/rtl/cart_a5.vhd',W)
f.r('''--pragma synthesis_off
              - (AD_CART & x"FF1FF" & '1')
--pragma synthesis_on
''','',2)
f.r('  SIGNAL iacc : uint4;\n','  SIGNAL iacc : uv4;\n')
f.r('  SIGNAL icart_acc_ddw : uint4;\n','  SIGNAL icart_acc_ddw : uv4;\n')
f.r('''  SHARED VARIABLE rmap_mem : arr_uv2(0 TO 256 * 16 - 1) := (OTHERS => ATTR_ROM); 
''','''  SIGNAL rmap_mem : arr_uv2(0 TO 256 * 16 - 1) := (OTHERS => ATTR_ROM);
''')
a=f.t.index('  TYPE arr_uint4 IS'); b=f.t.index(');\n',a)
blk=f.t[a:b]
new=blk.replace('  TYPE arr_uint4 IS ARRAY(natural RANGE <>) OF uint4;\n','').replace('arr_uint4','arr_uv4')
out=[]
for l in new.split('\n'):
    if re.fullmatch(r'\s*([0-9],)+[0-9]?\s*',l):
        out.append(re.sub(r'[0-9]',lambda m:'x"%s"'%m.group(0),l))
    else: out.append(l)
new='\n'.join(out); assert new.count('x"')==512,new.count('x"')
f.t=f.t[:a]+new+f.t[b:]; edits += 1
for i in range(4):
    n=['rden','wren','byen','bsen'][i]
    f.r('      %s<=to_unsigned(iacc,4)(%d); -- PHI4\n'%(n,i),'      %s<=iacc(%d); -- PHI4\n'%(n,i))
f.r('icart_acc_ddw<=to_integer(unsigned(ioctl_dout(3 DOWNTO 0)));','icart_acc_ddw<=unsigned(ioctl_dout(3 DOWNTO 0));')
f.r('icart_acc_ddw<=to_integer(unsigned(ioctl_dout(7 DOWNTO 4)));','icart_acc_ddw<=unsigned(ioctl_dout(7 DOWNTO 4));')
f.r('''      imap <= icart_map(idx); -- Remapping table
      IF icart_map_dwr='1' THEN
        icart_map(idx) <= icart_map_ddw;
      END IF;
    END IF;
  END PROCESS icarmap;
  
  icarmap2:PROCESS(clksys) IS
  BEGIN
    IF rising_edge(clksys) THEN
      IF icart_pwr='1' THEN
        icart_map(cidx) <= icart_dw(7 DOWNTO 0);
      END IF;
    END IF;
  END PROCESS icarmap2;
''','''      imap <= icart_map(idx); -- Remapping table
      -- one write port: the download and the CPU never write in the same clock
      IF icart_map_we='1' THEN
        icart_map(icart_map_wa) <= icart_map_wd;
      END IF;
    END IF;
  END PROCESS icarmap;

  icart_map_we <= icart_map_dwr OR icart_pwr;
  icart_map_wa <= idx WHEN icart_map_dwr='1' ELSE cidx;
  icart_map_wd <= icart_map_ddw WHEN icart_map_dwr='1' ELSE icart_dw(7 DOWNTO 0);
''')
f.r('  SIGNAL icart_map_da,icart_acc_da : uint9;\n','''  SIGNAL icart_map_da,icart_acc_da : uint9;
  SIGNAL icart_map_we : std_logic;
  SIGNAL icart_map_wa : uint9;
  SIGNAL icart_map_wd : uv8;
''')
f.r('  iacc <=icart_acc(idx) WHEN rising_edge(clksys);\n  \n','')
f.r('''  icaracc2:PROCESS(clksys) IS
  BEGIN
    IF rising_edge(clksys) THEN
''','''  icaracc2:PROCESS(clksys) IS
  BEGIN
    IF rising_edge(clksys) THEN
      iacc <= icart_acc(idx);
''')
f.r('  ifine <= icart_fine(idx) WHEN rising_edge(clksys);\n  \n','')
f.r('''  icarfine2:PROCESS(clksys) IS
  BEGIN
    IF rising_edge(clksys) THEN
''','''  icarfine2:PROCESS(clksys) IS
  BEGIN
    IF rising_edge(clksys) THEN
      ifine <= icart_fine(idx);
''')
f.r('''      IF rmap_wr='1' THEN
        rmap_mem(to_integer(rmap_a)) := rmap_dw;
      END IF;
    END IF;
  END PROCESS RMAP;

  -- DOWNLOAD ACCES
  RMAP2:PROCESS(clksys) IS
  BEGIN
    IF rising_edge(clksys) THEN
      IF rmap_dwr='1' THEN
        rmap_mem(to_integer(down_adrs(20 DOWNTO 9))) := ATTR_NOMAP;
      END IF;
    END IF;
  END PROCESS RMAP2;
''','''      IF rmap_we='1' THEN
        rmap_mem(to_integer(rmap_wa)) <= rmap_wd;
      END IF;
    END IF;
  END PROCESS RMAP;

  -- one write port: the download's clear goes before the CPU's
  rmap_we <= rmap_dwr OR rmap_wr;
  rmap_wa <= down_adrs(20 DOWNTO 9) WHEN rmap_dwr='1' ELSE rmap_a;
  rmap_wd <= ATTR_NOMAP WHEN rmap_dwr='1' ELSE rmap_dw;
''')
f.r('  SIGNAL rmap_dwr : std_logic;\n','''  SIGNAL rmap_dwr : std_logic;
  SIGNAL rmap_we : std_logic;
  SIGNAL rmap_wa : uv12;
  SIGNAL rmap_wd : uv2;
''')
f.r('''        sdram_state <= sDINIT;
      END IF;
''','''        sdram_state <= sDINIT;
        sdram_init <= '1'; -- only NOPs on the pins while the clocks change
      END IF;
''')
# the console's RAM is cleared in full before the cartridge area, however soon the first byte comes
f.r('  SIGNAL first : std_logic;\n','''  SIGNAL first : std_logic;
  -- stic.vhd's clear takes 2 clocks for each of 5040 addresses
  CONSTANT CLEAR_LEN : natural := 10240;
  SIGNAL clear_cpt : natural RANGE 0 TO CLEAR_LEN;
''')
f.r('''          down_adrs<=(OTHERS =>'0');
          IF ioctl_download='1' THEN
''','''          down_adrs<=(OTHERS =>'0');
          clear_cpt <= CLEAR_LEN;
          IF ioctl_download='1' THEN
''')
f.r('''          clear <= '1';
          down_adrs <= AD_CART & x"00000" & '0';
''','''          clear <= '1';
          IF clear_cpt/=0 THEN
            clear_cpt <= clear_cpt-1;
          END IF;
          down_adrs <= AD_CART & x"00000" & '0';
''')
for s in ('BIN','ICART'):
    f.r('''        WHEN sDOWN_%s_CLR =>
          ioctl_wait_l<='1';
          down_dw <=x"FFFF";
          down_req <='1';
          state <= sDOWN_%s_CLR2;
          rmap_dwr <= '1';
'''%(s,s),'''        WHEN sDOWN_%s_CLR =>
          ioctl_wait_l<='1';
          down_dw <=x"FFFF";
          IF clear_cpt/=0 THEN
            clear <= '1';
            clear_cpt <= clear_cpt-1;
          ELSE
            down_req <='1';
            state <= sDOWN_%s_CLR2;
            rmap_dwr <= '1';
          END IF;
'''%(s,s))
f.save()

print('%s: intv_vhdl_same, 5 copies, %d edits, %d failures' % ('FAILED' if bad else 'PASSED', edits, bad))
sys.exit(1 if bad else 0)
