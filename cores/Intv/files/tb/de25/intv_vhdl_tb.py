#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the lockstep benches of tb/de25/intv_vhdl.sh: one entity from two libraries, `up` (upstream's text) and `a5`
# (the DE25 build's), on the same inputs, every output compared on every clock. The port list is read from the source.
# usage: tb/de25/intv_vhdl_tb.py ENTITY SOURCE.vhd OUT.vhd [raw | icart | cfg | clear]     ENTITY: intv_core, jlp or ivoice
# clear: intv_core with a cartridge's first byte at once, not in lockstep; the shell script judges the RAM's count
import re
import sys

ent, src, dst = sys.argv[1:4]
part = (sys.argv[4:] or [''])[0]        # of intv_core: raw, icart, cfg or clear
clear = part == 'clear'
text = re.sub(r'--[^\n]*', '', open(src, encoding='utf-8').read())
m = re.search(r'ENTITY\s+%s\s+IS\s+PORT\s*\((.*?)\)\s*;\s*END' % ent, text, re.S | re.I)
ports = [(p.group(1), p.group(2).upper(), p.group(3).strip()) for p in
         re.finditer(r'(\w+)\s*:\s*(INOUT|IN|OUT)\s+([^;]+)', m.group(1), re.I)]
VEC = {'uv2': 2, 'uv8': 8, 'uv16': 16}


def typ(t):
    # the subtypes of base_pack as the ieee types they are, since each library has a base_pack of its own
    t = re.sub(r'\s+', ' ', t)
    if t.lower() in VEC:
        return 'unsigned(%d DOWNTO 0)' % (VEC[t.lower()] - 1)
    if t.lower() == 'natural':             # ivoice's divi, uint9 in both texts under test
        return 'natural RANGE 0 TO 511'
    return 'signed(15 DOWNTO 0)' if t.lower() == 'sv16' else t


CLK = {'intv_core': 'clksys', 'jlp': 'clk', 'ivoice': 'clksys'}[ent]
SKIP = ('sdram_', 'vga_clk')           # the controller is a stand-in, the video clock is the clock
outs = [p for p in ports if p[1] == 'OUT' and not p[0].startswith(SKIP)]
outs += [p for p in ports if p[0] == 'sdram_dq']      # the stand-in's sum over every access, address and data
# jlp: a write's own read data is the old word in one text and the new in the other, and nothing takes it
MASK = {'jlp': {'dr': "wr_d = '0'"}}.get(ent, {})



def exec_program():
    """The CP1610 program in the EXEC ROM: it reads and writes at random in every range the console decodes, keeps
    all it reads in R0 and writes R0 to the picture and sound registers, so one wrong word shows for good."""
    mem, labels, fix = [], {}, []

    def w(*v): mem.extend(v)
    def br(cond, to): fix.append((len(mem), to)); w(0x200 | cond, 0)
    def label(n): labels[n] = len(mem)
    # (mask, base): STIC, scratch RAM and sound, picture RAM, Intellicart banks, cartridge, ECS, GRAM, JLP, voice
    table = [(0x3F, 0), (0xFF, 0x100), (0x1FF, 0x200), (0x1F, 0x40), (0xFFF, 0x5000), (0xFFF, 0x6000), (0xFF, 0x200),
             (0xFFF, 0xD000), (0x1F, 0x40), (0xFFF, 0xA000), (0xFFF, 0x3000), (0x7FF, 0x4000), (0x1FFF, 0xE000), (0x1FFF, 0x8000),
             (1, 0x80), (0xF, 0xF0), (0xFFF, 0xB000), (0x7F, 0x5000), (0xFF, 0xD000), (0x3F, 0xA000), (0x3F, 0xB000), (0x7F, 0x9F80), (0xF, 0x1F0), (0xFFF, 0x7000), (0x7FF, 0x5800), (0xFFFF, 0)]
    # DIS; R3=$1234; R3^=[$5000]; R3+=++[$0300], so that no reset starts the same sequence again
    w(0x003, 0x2BB, 0x1234, 0x282, 0x5000, 0x1D3, 0x282, 0x300, 0x00A, 0x242, 0x300, 0x0D3)
    label('outer')
    for page in (0xD, 0xE, 0x2, 0xA, 0xB):                             # the ECS page registers
        w(0x2BA, page << 12 | 0xA51, 0x242, page << 12 | 0xFFF)
    w(0x2BA, 0x4A5A, 0x09D, 0x3BD, 0x3000); br(4, 'jlp')               # JLP on in a quarter of the passes, else off
    w(0x2BA, 0x6A7A)
    label('jlp')
    w(0x242, 0x8034, 0x2BC); tab = len(mem); w(0)                      # R4=table
    label('loop')
    w(0x09A, 0x04E, 0x0D3, 0x2FB, 0x3619, 0x099, 0x041)                # R3=5*R3+$3619; R1=swapped R3
    w(0x3A1, 0x2E1, 0x28A, 0x1D0, 0x040, 0x0D8)                        # R1=(R1&mask)+base; R0=swap(R0^[R1])+R3
    w(0x09A, 0x3BA, 0x0300); br(4, 'skip'); w(0x248)                   # [R1]=R0 three times in four
    label('skip')
    w(0x37C); end = len(mem); w(0)
    br(0xC, 'loop'); br(0, 'outer')
    mem[tab] = 0x1000 + len(mem)
    for t in table: w(*t)
    mem[end] = 0x1000 + len(mem)
    for at, to in fix:
        d = labels[to] - (at + 2)
        if d < 0: mem[at] |= 0x20; d = -d - 1
        mem[at + 1] = d
    return mem


PROG = exec_program()
STIM = {}
STIM['intv_core'] = '''
    PROCEDURE send(idx : natural; k : natural; v : natural) IS       -- byte K of a file, at the link's pace
    BEGIN
      ioctl_index <= std_logic_vector(to_unsigned(idx, 8));
      ioctl_download <= '1';
      -- a cartridge's first byte comes after the console's RAM is clear in both texts (10240 clocks in the build's)
      IF k = 0 AND idx = 1 THEN tick(11000); ELSIF k = 0 THEN tick(8); END IF;
      ioctl_addr <= std_logic_vector(to_unsigned(k, 25));
      ioctl_dout <= std_logic_vector(to_unsigned(v, 8));
      ioctl_wr <= '1'; tick(1); ioctl_wr <= '0'; tick(4);
      WHILE ioctl_wait_u = '1' OR ioctl_wait_n = '1' LOOP tick(1); END LOOP;
    END PROCEDURE;
    PROCEDURE done IS BEGIN tick(4); ioctl_download <= '0'; tick(2000); END PROCEDURE;
    TYPE arr_prog IS ARRAY(natural RANGE <>) OF natural;
    CONSTANT PROG : arr_prog := (%s);
    PROCEDURE boot IS
      VARIABLE v : natural;
    BEGIN
      FOR k IN 0 TO 36863 LOOP
        rnd(v);
        -- 10-bit words in the EXEC and ECS ROMs, so that random code decodes
        IF (k < 8192 OR k >= 12288) AND k MOD 2 = 0 THEN v := v MOD 4; END IF;
        IF k / 2 < PROG'length THEN
          v := PROG(k / 2);
          IF k MOD 2 = 0 THEN v := v / 256; ELSE v := v MOD 256; END IF;
        END IF;
        send(0, k, v);
      END LOOP;
      done;
    END PROCEDURE;
    PROCEDURE run(n : natural) IS
      VARIABLE v : natural;
    BEGIN
      FOR k IN 1 TO n LOOP
        rnd(v); joystick_0 <= to_unsigned(v * 65536 + v, 32);
        rnd(v); joystick_analog_1 <= to_unsigned(v * 256 + 255 - v, 16);
        reset <= '1'; tick(100); reset <= '0'; tick(800000);
      END LOOP;
    END PROCEDURE;
    PROCEDURE file_of(idx : natural; s : string) IS
    BEGIN
      FOR k IN s'range LOOP send(idx, k - s'low, character'pos(s(k))); END LOOP;
      done;
    END PROCEDURE;
    CONSTANT CFG : string := "[mapping]" & LF & "$0000 - $007F = $5000" & LF & "$1000 - $10FF = $D000 PAGE 1" & LF &
      "[memattr]" & LF & "$8800 - $881F = RAM 8" & LF & "$A000 - $A03F = RAM 16" & LF & "$B000 - $B03F = RAM 8" & LF & "[vars]" & LF & "ecs = 1" & LF & "jlp = 1" & LF;
    VARIABLE v : natural;
  BEGIN
    poreset <= '1'; pal <= '0'; swap <= '0'; ecs <= '1'; ivoice <= '1'; voice_gain <= "10"; jlp <= '1';
    mapp <= "0000"; format <= '0'; osd_pause <= '0'; reset <= '0'; img_mounted <= '0'; img_readonly <= '0';
    img_size <= to_unsigned(1048576, 64); sd_ack <= '0'; sd_buff_wr <= '0'; ioctl_download <= '0'; ioctl_wr <= '0';
    tick(50); poreset <= '0'; tick(400); live <= true;
    boot;
    -- PART raw
    FOR pass IN 0 TO 2 LOOP
      IF pass > 0 THEN boot; END IF;
      -- a raw cartridge, on the map its checksum picks, on map 4 and on map 9
      mapp <= std_logic_vector(to_unsigned(pass * 5, 4));
      FOR k IN 0 TO 16383 LOOP
        rnd(v); IF k = 0 THEN v := 18; ELSIF k MOD 2 = 0 THEN v := v MOD 4; END IF;
        send(1, k, v);
      END LOOP;
      done; run(4);
    END LOOP;
    -- PART icart
    -- an Intellicart file: one zone $5000-$5FFF, then its checksum, the enable table and the fine table
    send(1, 0, 16#A8#); send(1, 1, 1); send(1, 2, 254); send(1, 3, 16#50#); send(1, 4, 16#5F#);
    FOR k IN 0 TO 8191 LOOP rnd(v); IF k MOD 2 = 0 THEN v := v MOD 4; END IF; send(1, 5 + k, v); END LOOP;
    send(1, 8197, 0); send(1, 8198, 0);
    -- zones 0 and 1 enabled in full, or no bank register can be written
    FOR k IN 0 TO 15 LOOP rnd(v); IF k = 0 THEN v := 255; END IF; send(1, 8199 + k, v); END LOOP;
    FOR k IN 0 TO 31 LOOP send(1, 8215 + k, 7); END LOOP;
    done; run(6);
    -- a raw cartridge on map 0, whose banks the bank registers have changed (NOTES.md, cart.vhd:957)
    mapp <= "0000";
    FOR k IN 0 TO 16383 LOOP rnd(v); send(1, k, v); END LOOP;
    done; run(4);
    -- PART cfg
    -- a raw file and its CFG file: the parser ROM runs at three times the speed and maps it
    format <= '1'; tick(100);
    FOR k IN 0 TO 16383 LOOP rnd(v); IF k MOD 2 = 0 THEN v := v MOD 4; END IF; send(1, k, v); END LOOP;
    done; file_of(2, CFG);
    -- the parser drops jlp_up at its start and raises it at the file's last line; then it resets itself into the new map
    FOR k IN 1 TO 1500 LOOP EXIT WHEN jlp_up_u = '0'; tick(1000); END LOOP;
    ASSERT jlp_up_u = '0' REPORT "FAIL intv_core: the parser did not start" SEVERITY failure;
    FOR k IN 1 TO 2000 LOOP EXIT WHEN jlp_up_u = '1'; tick(20000); END LOOP;
    ASSERT jlp_up_u = '1' REPORT "FAIL intv_core: the parser did not end" SEVERITY failure;
    tick(1000000);
    run(4);
'''
if clear:
    a = STIM['intv_core'].split('    -- PART icart')[0]
    a = a.replace('tick(11000)', 'tick(first)').replace('FOR pass IN 0 TO 2', 'FOR pass IN 0 TO 0')
    a = a.replace('live <= true', 'live <= false').replace('PROCEDURE send(', 'VARIABLE first : natural := 11000;\n    PROCEDURE send(', 1)
    STIM['intv_core'] = a + '''    -- another cartridge, its first byte 8 clocks after the download starts, then an Intellicart file the same way
    first := 8;
    FOR k IN 0 TO 63 LOOP rnd(v); IF k MOD 2 = 0 THEN v := v MOD 4; END IF; send(1, k, v); END LOOP;
    done; run(4);
    send(1, 0, 16#A8#); send(1, 1, 1); send(1, 2, 254);
    done;
    REPORT "PASS clear";
    stop <= true;
    WAIT;
'''
elif part:
    head, *parts = re.split(r'    -- PART (\w+)\n', STIM['intv_core'])
    STIM['intv_core'] = head + dict(zip(parts[::2], parts[1::2]))[part] + "    ioctl_download <= '1'; tick(10);       -- the last coverage line\n"
STIM['intv_core'] = STIM['intv_core'].replace('(%s)', '(' + ', '.join(
    ('\n      ' if i % 16 == 0 else '') + str(v) for i, v in enumerate(PROG)) + ')', 1)
STIM['jlp'] = '''
    PROCEDURE cpu(a, d : natural; w : std_logic) IS
    BEGIN
      ad <= to_unsigned(a, 16); dw <= to_unsigned(d, 16); wr <= w; tick(1); wr <= '0'; tick(2);
    END PROCEDURE;
    PROCEDURE sector(put : boolean) IS                    -- the host's side of one 512-byte sector
      VARIABLE v : natural;
    BEGIN
      sd_ack <= '1'; tick(4);
      FOR k IN 0 TO 511 LOOP
        rnd(v); sd_buff_addr <= to_unsigned(k, 9); sd_buff_dout <= std_logic_vector(to_unsigned(v, 8)); tick(3);
        IF put THEN sd_buff_wr <= '1'; tick(1); sd_buff_wr <= '0'; END IF;
      END LOOP;
      tick(2); sd_ack <= '0'; tick(2);
    END PROCEDURE;
    VARIABLE v, w, x : natural;
  BEGIN
    reset_na <= '0'; wr <= '0'; ad <= (OTHERS => '0'); dw <= (OTHERS => '0'); img_mounted <= '0'; img_readonly <= '0';
    img_size <= to_unsigned(1048576, 64); sd_ack <= '0'; sd_buff_addr <= (OTHERS => '0'); sd_buff_wr <= '0';
    sd_buff_dout <= x"00"; tick(20); reset_na <= '1'; tick(20);
    FOR k IN 0 TO 8191 LOOP rnd(v); rnd(w); cpu(16#8000# + k, v * 256 + w, '1'); END LOOP;
    tick(20000); live <= true;
    FOR n IN 1 TO 60 LOOP
      -- the multiplier, the divider, the checksum, the random number and the RAM above $9000
      FOR k IN 1 TO 200 LOOP
        rnd(v); rnd(w); rnd(x);
        cpu(16#9F80# + x MOD 128, v * 256 + w, '1'); tick(40); cpu(16#9F80# + w MOD 128, 0, '0');
        cpu(16#9000# + 15 * x, w * 256 + v, '1'); cpu(16#9000# + 15 * w, 0, '0');
      END LOOP;
      -- a flash command on RAM below $8800; the sectors it asks for
      rnd(v); cpu(16#8025#, 16#0040# + v, '1'); rnd(v); cpu(16#8026#, 16#00C0# + v MOD 128, '1');
      CASE n MOD 3 IS
        WHEN 0 => cpu(16#802D#, 16#C0DE#, '1');
        WHEN 1 => cpu(16#802E#, 16#DEC0#, '1');
        WHEN OTHERS => cpu(16#802F#, 16#BEEF#, '1');
      END CASE;
      FOR k IN 1 TO 1000 LOOP
        IF sd_rd_u = '1' THEN sector(true); ELSIF sd_wr_u = '1' THEN sector(false); ELSE tick(1); END IF;
      END LOOP;
      sectors := sectors + 1;
      FOR k IN 0 TO 511 LOOP cpu(16#8040# + k, 0, '0'); END LOOP;
    END LOOP;
    -- the row register written while a request is up: upstream's sector number moves, the build's holds
    live <= false;
    cpu(16#8026#, 16#00C8#, '1'); cpu(16#802E#, 16#DEC0#, '1'); tick(10);
    ASSERT sd_rd_n = '1' AND to_integer(sd_lba_n) = 4 REPORT "FAIL jlp: no request for sector 4" SEVERITY failure;
    cpu(16#8026#, 16#00F0#, '1'); tick(10);
    ASSERT to_integer(sd_lba_u) = 24 REPORT "FAIL jlp: the write did not reach the row register" SEVERITY failure;
    ASSERT sd_rd_n = '1' AND to_integer(sd_lba_n) = 4 REPORT "FAIL jlp: sd_lba moved under a request" SEVERITY failure;
'''
STIM['ivoice'] = '''
    PROCEDURE put(a, d : natural) IS       -- wr is up in the clock of phi_cpu, the only one in which the chip takes a word
    BEGIN
      ad <= to_unsigned(a, 16); dw <= to_unsigned(d, 16); wr <= '1'; tick(1);
      WHILE phi_cpu = '0' LOOP tick(1); END LOOP;
      wr <= '0'; tick(4);
    END PROCEDURE;
    VARIABLE v, w, x : natural;
  BEGIN
    reset_na <= '0'; wr <= '0'; ad <= (OTHERS => '0'); dw <= (OTHERS => '0'); divi <= 358; gain <= "10";
    rom_voice_wr <= '0'; tick(20);
    FOR k IN 0 TO 2047 LOOP
      rnd(v);
      -- a phrase every 16 bytes: a jump or a call to $1800, which is the FIFO, random codes, then zeros, which end it
      IF k MOD 32 = 0 THEN v := 16#E1#; ELSIF k MOD 32 = 16 THEN v := 16#D1#;
      ELSIF k MOD 16 = 1 OR k MOD 16 > 10 THEN v := 0; END IF;
      rom_aw <= to_unsigned(k, 16); rom_dw <= to_unsigned(v, 8); rom_voice_wr <= '1'; tick(1);
    END LOOP;
    rom_voice_wr <= '0'; reset_na <= '1'; tick(2000); live <= true;
    -- a sound lasts up to 63 times 255 samples of 4284 clocks, so each phrase gets a reset, words in the FIFO, its
    -- address and 25 samples, with more words while it runs
    FOR k IN 1 TO 120 LOOP
      put(16#0081#, 16#0400#);
      FOR j IN 1 TO 24 LOOP
        rnd(v); rnd(w); rnd(x);
        IF j > 4 AND x MOD 4 = 0 THEN put(16#0081#, 0); ELSE put(16#0081#, (v MOD 4) * 256 + w); END IF;
      END LOOP;
      rnd(w); IF k MOD 4 /= 0 THEN w := (w / 8) * 8; END IF;
      put(16#0080#, w);
      IF k = 60 THEN divi <= 400; END IF;
      FOR j IN 1 TO 25 LOOP rnd(v); rnd(w); tick(4284); put(16#0080# + v MOD 2, (v / 64) * 256 + w); END LOOP;
    END LOOP;
'''
decl, mapu, mapn, cmp_ = [], [], [], []
for n, d, t in ports:
    if n == CLK:
        mapu.append((n, 'clk_t')); mapn.append((n, 'clk_t'))
        continue
    if d == 'IN':
        decl.append('  SIGNAL %s : %s;' % (n, typ(t)))
        mapu.append((n, n)); mapn.append((n, n))
        continue
    for s, mp in (('u', mapu), ('n', mapn)):
        decl.append('  SIGNAL %s_%s : %s;' % (n, s, typ(t)))
        mp.append((n, '%s_%s' % (n, s)))
for n, d, t in outs:
    # as bits: numeric_std calls two equal vectors with a 'U' in them different
    c = ('%s_u /= %s_n' if typ(t).startswith('std_logic') else 'std_logic_vector(%s_u) /= std_logic_vector(%s_n)') % (n, n)
    if n in MASK:
        c = '%s AND %s' % (MASK[n], c)
    cmp_.append('''        IF %s THEN
          bad := bad + 1;
          ASSERT bad > 5 REPORT "%s differs" SEVERITY warning;
        END IF;''' % (c, n))
phi = "  phi <= '1' WHEN cyc MOD 12 = 0 ELSE '0';\n  phi_cpu <= '1' WHEN cyc MOD 48 = 0 ELSE '0';\n" if ent == 'ivoice' else ''
# an output that must keep changing, or the bench compared a dead design
act = {'intv_core': 'vga_r', 'jlp': 'dr', 'ivoice': 'sound'}[ent]
decl.append('  SIGNAL last : std_logic_vector(%s_u\'range);' % act)
wrd = '      wr_d <= wr;\n' if ent == 'jlp' else ''
out = '''-- written by tb/de25/intv_vhdl_tb.py
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
LIBRARY up;
LIBRARY a5;
ENTITY %(ent)s_tb IS END ENTITY;
ARCHITECTURE bench OF %(ent)s_tb IS
  SIGNAL clk_t, wr_d : std_logic := '0';
  SIGNAL cyc, moves, compared : natural := 0;
  SIGNAL live, stop : boolean := false;
  SHARED VARIABLE bad, sectors, xs : natural := 0;
%(decl)s
BEGIN
  clk_t <= NOT clk_t AFTER 10 ns WHEN NOT stop;
%(phi)s
  dut_u : ENTITY up.%(ent)s PORT MAP (
%(mapu)s);
  dut_n : ENTITY a5.%(ent)s PORT MAP (
%(mapn)s);

  PROCESS (clk_t) IS
  BEGIN
    IF rising_edge(clk_t) THEN
      cyc <= cyc + 1;
%(wrd)s    ELSIF falling_edge(clk_t) AND live THEN
      compared <= compared + 1;
      last <= std_logic_vector(%(act)s_u);
      IF last /= std_logic_vector(%(act)s_u) THEN moves <= moves + 1; END IF;
%(cmp)s
      FOR i IN %(act)s_u'range LOOP
        IF %(act)s_u(i) /= '0' AND %(act)s_u(i) /= '1' THEN xs := xs + 1; EXIT; END IF;
      END LOOP;
      ASSERT bad < 50 REPORT "FAIL %(ent)s: 50 differences after " & integer'image(moves) & " output changes" SEVERITY failure;
    END IF;
  END PROCESS;

  PROCESS IS
    VARIABLE lfsr : unsigned(30 DOWNTO 0) := to_unsigned(12345, 31);
    PROCEDURE tick(n : natural) IS BEGIN FOR i IN 1 TO n LOOP WAIT UNTIL rising_edge(clk_t); END LOOP; END PROCEDURE;
    PROCEDURE rnd(v : OUT natural) IS                     -- 0 to 255
    BEGIN
      FOR i IN 1 TO 8 LOOP lfsr := lfsr(29 DOWNTO 0) & (lfsr(30) XOR lfsr(27)); END LOOP;
      v := to_integer(lfsr(7 DOWNTO 0));
    END PROCEDURE;
%(stim)s
    -- an unknown bit would hide a difference
    ASSERT xs = 0 REPORT "FAIL %(ent)s: unknown bits in " & integer'image(xs) & " clocks" SEVERITY failure;
    ASSERT bad = 0 AND moves > 100 REPORT "FAIL %(ent)s: " & integer'image(bad) & " differences, " &
      integer'image(moves) & " output changes" SEVERITY failure;
    REPORT "PASS %(ent)s: " & integer'image(compared) & " clocks in lockstep, " & integer'image(moves) & " output changes";
    stop <= true;
    WAIT;
  END PROCESS;
END ARCHITECTURE;
''' % dict(ent=ent, decl='\n'.join(decl), phi=phi, act=act, wrd=wrd, cmp='\n'.join(cmp_),
           mapu=',\n'.join('    %s => %s' % p for p in mapu), mapn=',\n'.join('    %s => %s' % p for p in mapn),
           stim=STIM[ent].strip('\n'))
open(dst, 'w').write(out)
print('%s: %d ports, %d outputs compared' % (dst, len(ports), len(outs)))
