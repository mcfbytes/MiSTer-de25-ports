#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/vic20_vhdl.sh. Writes a lockstep bench: one entity from two libraries, `up` (upstream's text) and `a5` (the
# DE25 build's), on the same inputs, every output compared on every clock; the port list is read from the source.
# usage: vic20_vhdl_tb.py ENTITY SOURCE.vhd OUT.vhd     ENTITY: gen_dpram, c1530 or vic20
#        vic20_vhdl_tb.py zero IN.vhd OUT.vhd           a value of 0 for every signal without one, as the FPGA powers up;
#                                                       and `entity` for GHDL where an instance names work.x alone
import re
import sys

ent, src, dst = sys.argv[1:4]
raw = open(src, encoding='latin-1').read().replace('\r\n', '\n')
if ent == 'zero':
    raw = re.sub(r'(?im)^(\s*signal\s+[\w\s,]+:\s*)(std_logic|(?:std_logic_vector|unsigned|signed)\s*\([^;:]*\))(\s*;)',
                 lambda m: m.group(1) + m.group(2) + (" := '0'" if m.group(2).lower() == 'std_logic' else " := (others => '0')") + m.group(3), raw)
    # an output port is a register too in this code: keybd's restore_key left an X that spread to the whole CPU
    raw = re.sub(r'(?i)(:\s*(?:out|buffer)\s+)(std_logic_vector\s*\((?:[^()]|\([^()]*\))*\)|std_logic\b)(?!\s*:=)',
                 lambda m: m.group(1) + m.group(2) + (" := '0'" if m.group(2).lower() == 'std_logic' else " := (others => '0')"), raw)
    raw = re.sub(r'(?m)^(\s*\w+\s*:\s*)(work\.\w+\s*)$', r'\1entity \2', raw)
    # a ROM's file: the pattern the a5 model gives its own
    raw = raw.replace('shared variable ram : memory_t;', '''function pat return memory_t is variable m : memory_t; begin
		for i in m'range loop m(i) := std_logic_vector(to_unsigned((i * 37 + i / 8) mod 256, 8)); end loop; return m; end function;
	shared variable ram : memory_t := pat;''')
    # upstream's c1530 names its FIFO before the file defines it, which GHDL refuses: the FIFO first
    i = raw.find('\nLIBRARY ieee;\nUSE ieee.std_logic_1164.all;\n\nLIBRARY altera_mf;')
    if i > 0 and 'ENTITY tap_fifo' in raw[i:]:
        raw = raw[i:] + '\n' + raw[:i]
    open(dst, 'w', encoding='latin-1').write(raw)
    sys.exit(0)

text = re.sub(r'--[^\n]*', '', raw)
m = re.search(r'\bentity\s+%s\s+is\b(.*?)\bend\b' % ent, text, re.S | re.I)
body = m.group(1)
gen = dict(re.findall(r'(\w+)\s*:\s*integer\s*:=\s*(\d+)', body, re.I))
body = body[re.search(r'\bport\s*\(', body, re.I).end():]
ports = []
for names, d, t in re.findall(r'([\w\s,]+?):\s*(buffer|inout|in|out)\s+(std_logic_vector\s*\([^)]*\)|std_logic)', body, re.I):
    for g, v in gen.items():
        t = re.sub(r'\b%s\b' % g, v, t, flags=re.I)
    ports += [(n.strip(), d.upper(), t) for n in names.split(',')]
outs = [p for p in ports if p[1] != 'IN']

STIM = {}
STIM['gen_dpram'] = ('q_a', '''
		variable a, b, v, w : natural;
	begin
		clock_a_en <= true; enable_a <= '1'; enable_b <= '1'; cs_a <= '1'; cs_b <= '1'; wren_a <= '0'; wren_b <= '0'; tick(3);
		for k in 1 to 60000 loop
			rnd(a); rnd(b); rnd(v); rnd(w);
			enable_a <= bit_of(v, 0); enable_b <= bit_of(v, 1); wren_a <= bit_of(v, 2); wren_b <= bit_of(v, 3);
			cs_a <= bit_of(v, 4) or bit_of(v, 5); cs_b <= bit_of(v, 6) or bit_of(v, 7);
			-- one word in both ports is undefined when one of them writes
			if a mod 64 = b mod 64 and v / 4 mod 4 /= 0 then b := b + 1; end if;
			address_a <= std_logic_vector(to_unsigned(a mod 64, 8)); address_b <= std_logic_vector(to_unsigned(b mod 64, 8));
			data_a <= std_logic_vector(to_unsigned(w, 8)); data_b <= std_logic_vector(to_unsigned(255 - w, 8));
			tick(1); live <= true;
		end loop;
''')
STIM['c1530'] = ('cass_read', '''
		variable v, w, n_fed, long : natural := 0;
		-- N bytes, never a byte into a full FIFO. Versions 1 and 2 take the 3 bytes after a 0 as a length: the last one is 0
		-- here, or a single pulse lasts up to 500 million clocks. The player skips the first 21 bytes: none of them is 0
		procedure feed(n : natural; fast : boolean) is
		begin
			for k in 1 to n loop
				while tap_fifo_wrfull_u = '1' loop tick(1); end loop;
				rnd(v);
				n_fed := n_fed + 1;
				if long > 0 then
					long := long - 1;
					if long = 0 then v := 0; elsif long = 1 then v := v mod 3; end if;
				elsif v mod 32 = 0 and n_fed > 22 then
					v := 0; if tap_version /= "00" then long := 3; end if;   -- a long pulse now and then
				else v := 1 + v mod 24; end if;
				host_tap_in <= std_logic_vector(to_unsigned(v, 8)); host_tap_wrreq <= '1'; tick(1); host_tap_wrreq <= '0';
				if fast then tick(2); else rnd(w); tick(2 + w); end if;
			end loop;
		end procedure;
	begin
		clock_a_en <= true; restart_tape <= '1'; wav_mode <= '0'; host_tap_wrreq <= '0'; osd_play_stop_toggle <= '0';
		cass_write <= '0'; cass_motor <= '1'; ear_input <= '0'; tap_version <= "00"; host_tap_in <= x"00";
		tick(20); live <= true;
		for ver in 0 to 2 loop
			tap_version <= std_logic_vector(to_unsigned(ver, 2)); restart_tape <= '1'; tick(5); restart_tape <= '0'; tick(5); n_fed := 0; long := 0;
			-- the FIFO is full before the tape runs, as the core's reader makes it
			feed(64, true); osd_play_stop_toggle <= '1'; tick(4); osd_play_stop_toggle <= '0'; cass_motor <= '0';
			feed(400, true); cass_motor <= '1'; tick(400000); cass_motor <= '0'; feed(300, false);
			tick(1200000);                                  -- until it runs dry: the error flag
		end loop;
''')
STIM['vic20'] = ('o_video_r', '''
		variable v, w : natural;
		-- in passes 1, 3: a picture and three voices, then scan the keyboard and read joystick, colour RAM, an open bus and the raster, all to RAM
		type prog_t is array(natural range <>) of natural;
		constant prog : prog_t := (16#78#, 16#A2#, 16#FF#, 16#9A#, 16#A2#, 16#0F#, 16#BD#, 16#6C#, 16#E0#, 16#9D#, 16#00#, 16#90#, 16#CA#, 16#10#, 16#F7#, 16#A9#,
			16#FF#, 16#8D#, 16#22#, 16#91#, 16#A9#, 16#00#, 16#8D#, 16#23#, 16#91#, 16#A9#, 16#FE#, 16#85#, 16#10#, 16#A5#, 16#10#, 16#8D#,
			16#20#, 16#91#, 16#AD#, 16#21#, 16#91#, 16#9D#, 16#00#, 16#10#, 16#A9#, 16#00#, 16#8D#, 16#22#, 16#91#, 16#A9#, 16#FF#, 16#8D#,
			16#23#, 16#91#, 16#A5#, 16#10#, 16#8D#, 16#21#, 16#91#, 16#AD#, 16#20#, 16#91#, 16#9D#, 16#00#, 16#11#, 16#A9#, 16#00#, 16#8D#,
			16#23#, 16#91#, 16#A9#, 16#FF#, 16#8D#, 16#22#, 16#91#, 16#AD#, 16#11#, 16#91#, 16#9D#, 16#00#, 16#94#, 16#BD#, 16#00#, 16#50#,
			16#9D#, 16#00#, 16#1E#, 16#BD#, 16#00#, 16#94#, 16#9D#, 16#00#, 16#12#, 16#AD#, 16#04#, 16#90#, 16#9D#, 16#00#, 16#13#, 16#38#,
			16#26#, 16#10#, 16#B0#, 16#04#, 16#A9#, 16#FE#, 16#85#, 16#10#, 16#E8#, 16#4C#, 16#1D#, 16#E0#, 16#0C#, 16#26#, 16#96#, 16#2E#,
			16#00#, 16#F0#, 16#00#, 16#00#, 16#FF#, 16#FF#, 16#9A#, 16#A5#, 16#C3#, 16#90#, 16#4F#, 16#1B#);
		-- in passes 0 and 2: read and write at random over the whole map, every other time at the VIC, the VIAs and the characters;
		-- a running sum of what was read is what it writes
		constant walk : prog_t := (16#78#, 16#A2#, 16#FF#, 16#9A#, 16#A5#, 16#FB#, 16#09#, 16#01#, 16#85#, 16#FB#, 16#A5#, 16#FB#, 16#0A#, 16#26#, 16#FC#, 16#90#,
			16#02#, 16#49#, 16#2D#, 16#85#, 16#FB#, 16#A5#, 16#FB#, 16#85#, 16#F9#, 16#A5#, 16#FC#, 16#4A#, 16#90#, 16#06#, 16#29#, 16#03#,
			16#09#, 16#90#, 16#D0#, 16#02#, 16#A5#, 16#FC#, 16#85#, 16#FA#, 16#A0#, 16#00#, 16#B1#, 16#F9#, 16#26#, 16#FD#, 16#65#, 16#FD#,
			16#85#, 16#FD#, 16#A5#, 16#FA#, 16#C9#, 16#04#, 16#90#, 16#04#, 16#A5#, 16#FD#, 16#91#, 16#F9#, 16#B1#, 16#F9#, 16#26#, 16#FD#,
			16#65#, 16#FD#, 16#85#, 16#FD#, 16#4C#, 16#0A#, 16#E0#);
		procedure poke(a, b : natural) is
		begin
			conf_ai <= std_logic_vector(to_unsigned(a, 16)); conf_di <= std_logic_vector(to_unsigned(b, 8));
			conf_wr <= '1'; tick(1); conf_wr <= '0'; tick(1);
		end procedure;
		procedure load(first, last : natural) is
		begin
			for a in first to last loop
				rnd(v); if v mod 32 = 18 or v = 2 or v = 34 or v = 66 or v = 98 then v := 234; end if;   -- no opcode that stops the CPU
				conf_ai <= std_logic_vector(to_unsigned(a, 16)); conf_di <= std_logic_vector(to_unsigned(v, 8));
				conf_wr <= '1'; tick(1); conf_wr <= '0'; tick(1);
			end loop;
		end procedure;
		procedure key(code : natural) is
		begin
			ps2_key <= not ps2_key(10) & '1' & std_logic_vector(to_unsigned(code, 9)); tick(40000);
			ps2_key <= not ps2_key(10) & '0' & std_logic_vector(to_unsigned(code, 9)); tick(5000);
		end procedure;
	begin
		clock_a_en <= true; i_reset <= '1'; clk_i <= '1'; data_i <= '1'; i_joy <= "1111"; i_fire <= '1'; i_potx <= x"40"; i_poty <= x"80";
		i_ram_ext_ro <= "00000"; i_ram_ext <= "11111"; i_extmem_en <= '0'; i_center <= "00"; i_pal <= '1'; i_wide <= '0';
		ps2_key <= (others => '0'); cass_read <= '1'; cass_sw <= '1'; rom_std <= '0'; conf_wr <= '0'; conf_ai <= x"0000"; conf_di <= x"00";
		tick(100);
		for pass in PASS_A to PASS_B loop
			i_reset <= '1'; tick(40);
			load(16#0000#, 16#7FFF#); load(16#9400#, 16#97FF#); load(16#A000#, 16#BFFF#); load(16#C000#, 16#FFFF#);
			-- the PAL kernal is loaded at C000 and the NTSC one at E000; all three vectors go to the program
			if pass mod 2 = 1 then for i in prog'range loop poke(16#C000# + i, prog(i)); poke(16#E000# + i, prog(i)); end loop;
			else for i in walk'range loop poke(16#C000# + i, walk(i)); poke(16#E000# + i, walk(i)); end loop; end if;
			for i in 0 to 2 loop
				poke(16#DFFA# + 2 * i, 16#00#); poke(16#DFFB# + 2 * i, 16#E0#); poke(16#FFFA# + 2 * i, 16#00#); poke(16#FFFB# + 2 * i, 16#E0#);
			end loop;
			i_pal <= bit_of(pass, 0); i_extmem_en <= bit_of(pass, 1); i_ram_ext_ro <= (others => bit_of(pass, 2));
			i_center <= std_logic_vector(to_unsigned(pass mod 4, 2)); rom_std <= bit_of(pass, 2);
			i_reset <= '0'; live <= true;
			for k in 1 to RESETS loop
				rnd(v); rnd(w); i_joy <= std_logic_vector(to_unsigned(v mod 16, 4)); i_fire <= bit_of(w, 0);
				i_potx <= std_logic_vector(to_unsigned(v, 8)); i_poty <= std_logic_vector(to_unsigned(w, 8));
				cass_read <= bit_of(v, 5); cass_sw <= bit_of(v, 6); clk_i <= bit_of(v, 4); data_i <= bit_of(w, 4);
				i_reset <= '1'; tick(64 + w); i_reset <= '0'; tick(20000);
				for q in 1 to 14 loop rnd(v); key(16#0D# + v mod 80); end loop;   -- most of these codes are keys, held for a whole scan
				tick(50000);
			end loop;
		end loop;
''')
act, stim = STIM[ent]
CLKS = {'clock_a', 'clock_b', 'clk32', 'i_sysclk', 'conf_clk'}
decl, mapu, mapn, cmp_ = [], [], [], []
for n, d, t in ports:
    if n.lower() in CLKS or (ent == 'vic20' and n.lower() == 'i_sysclk_en') or (ent == 'vic20' and n.lower() == 'i_extmem_data'):
        s = {'i_sysclk_en': 'en4', 'i_extmem_data': 'ext_d'}.get(n.lower(), 'clk_t')
        mapu.append((n, s)); mapn.append((n, s))
    elif d == 'IN':
        decl.append('  signal %s : %s;' % (n, t)); mapu.append((n, n)); mapn.append((n, n))
    else:
        for s, mp in (('u', mapu), ('n', mapn)):
            decl.append('  signal %s_%s : %s;' % (n, s, t)); mp.append((n, '%s_%s' % (n, s)))
for n, d, t in outs:
    cmp_.append('        if is_x(%s_u) then xs := xs + 1; assert xs > 5 report "%s has an unknown value" severity warning; end if;' % (n, n))
    cmp_.append('        if %s_u /= %s_n then bad := bad + 1; assert bad > 5 report "%s differs" severity warning; end if;' % (n, n, n))
extra = '''  -- the clock enable of VIC20.sv, one clock in four; external memory answers with a function of its address
  en4 <= '1' when cyc mod 4 = 0 else '0';
  ext_d <= o_extmem_addr_u(7 downto 0) xor o_extmem_addr_u(15 downto 8);
  -- coverage: the CPU's addresses seen, by region
  process (clk_t) is
    type seen_t is array(0 to 65535) of boolean;
    variable seen : seen_t := (others => false);
    variable a : natural;
  begin
    if rising_edge(clk_t) and live and not is_x(o_extmem_addr_u) then
      a := to_integer(unsigned(o_extmem_addr_u));
      if not seen(a) then
        seen(a) := true;
        case a is
          when 16#0000# to 16#8FFF# => cov(0) <= cov(0) + 1;
          when 16#9000# to 16#900F# => cov(1) <= cov(1) + 1;
          when 16#9110# to 16#912F# => cov(2) <= cov(2) + 1;
          when 16#9400# to 16#97FF# => cov(3) <= cov(3) + 1;
          when 16#C000# to 16#FFFF# => cov(4) <= cov(4) + 1;
          when others => null;
        end case;
      end if;
    end if;
  end process;
''' if ent == 'vic20' else ''
covr = ''' & "; addresses: RAM and characters " & integer'image(cov(0)) & ", VIC " & integer'image(cov(1)) &
      ", VIAs " & integer'image(cov(2)) & ", colour " & integer'image(cov(3)) & ", ROM " & integer'image(cov(4))''' if ent == 'vic20' else ''
out = '''-- written by tb/de25/vic20_vhdl_tb.py
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;
library a5;
entity %(ent)s_tb is generic (PASS_A : natural := 0; PASS_B : natural := 7; RESETS : natural := 12); end entity;
architecture bench of %(ent)s_tb is
  signal clk_t, en4 : std_logic := '0';
  signal ext_d : std_logic_vector(7 downto 0);
  type cov_t is array(0 to 4) of natural;
  signal cov : cov_t := (others => 0);
  signal cyc, moves, compared : natural := 0;
  signal live, stop, clock_a_en : boolean := false;
  shared variable bad, xs : natural := 0;          -- an X would hide what comes after it: none may be there
%(decl)s
  signal last : %(act_t)s;
begin
  clk_t <= not clk_t after 10 ns when not stop;
%(extra)s
  dut_u : entity up.%(ent)s port map (
%(mapu)s);
  dut_n : entity a5.%(ent)s port map (
%(mapn)s);

  process (clk_t) is
  begin
    if rising_edge(clk_t) then
      cyc <= cyc + 1;
    elsif falling_edge(clk_t) and live then
      compared <= compared + 1;
      last <= %(act)s_u;
      if last /= %(act)s_u then moves <= moves + 1; end if;
%(cmp)s
    end if;
  end process;

  process is
    variable lfsr : unsigned(30 downto 0) := to_unsigned(12345 + 77 * PASS_A, 31);
    procedure tick(n : natural) is begin for i in 1 to n loop wait until rising_edge(clk_t); end loop; end procedure;
    procedure rnd(v : out natural) is                     -- 0 to 255
    begin
      for i in 1 to 8 loop lfsr := lfsr(29 downto 0) & (lfsr(30) xor lfsr(27)); end loop;
      v := to_integer(lfsr(7 downto 0));
    end procedure;
    function bit_of(v, n : natural) return std_logic is
    begin
      if v / 2**n mod 2 = 1 then return '1'; end if;
      return '0';
    end function;
%(stim)s
    assert bad = 0 and xs = 0 and moves > 100 report "FAIL %(ent)s: " & integer'image(bad) & " differences, " & integer'image(xs) & " unknown values, " &
      integer'image(moves) & " output changes"%(covr)s severity failure;
    report "PASS %(ent)s: " & integer'image(compared) & " clocks in lockstep, " & integer'image(moves) & " output changes"%(covr)s;
    stop <= true;
    wait;
  end process;
end architecture;
''' % dict(ent=ent, decl='\n'.join(decl), act=act, act_t=[t for n, d, t in ports if n.lower() == act][0], extra=extra, covr=covr,
           cmp='\n'.join(cmp_), stim=stim.strip('\n'),
           mapu=',\n'.join('    %s => %s' % p for p in mapu), mapn=',\n'.join('    %s => %s' % p for p in mapn))
open(dst, 'w').write(out)
print('%s: %d ports, %d outputs compared' % (dst, len(ports), len(outs)))
