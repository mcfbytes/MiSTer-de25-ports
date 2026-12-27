#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/pcw_lock.sh. usage: pcw_lock.py OUT UPSTREAM
# OUT/ram.hex: a Z80 test program of our own; its first 275 bytes take the boot code's place in both texts' boot_loader.sv.
# OUT/hps_io.sv: the ports of sys/hps_io.sv, driven by the bench. OUT/up, OUT/a5: the core's files of the directory UPSTREAM
# and of this tree, with the few edits that the bench or Verilator needs (each counted).
import os, re, sys
O, UP = sys.argv[1:3]
mem = bytearray(0x600); lab, fix, pc = {}, [], 0
def org(a): global pc; pc = a
def L(n): assert n not in lab, n; lab[n] = pc
def b(s, j=None, r=None):   # opcode bytes; j: a 16-bit label; r: a relative one
    global pc
    for x in bytes.fromhex(s): mem[pc] = x; pc += 1
    if j: fix.append((pc, j, 0)); pc += 2
    if r: fix.append((pc, r, 1)); pc += 1
CALL = lambda n: b('CD', n)
RND = lambda: CALL('rnd')
def PUT(s): b(s); CALL('put')
org(0); b('F3 C3', 'start')
org(0x38); b('F5 DBF4 3A002F 3C 32002F F1 FB C9')        # the timer's interrupt: reading F4 ends it; INC (2F00)
org(0x66); b('F5 3A072F 3C 32072F F1 ED45')              # the disk's NMI: INC (2F07)
org(0x80); L('rnd')                                      # HL = the next of 65535 numbers, A = H
b('2A022F 7C 1F 7D 1F AC 67 7D 1F 7C 1F AD 6F AC 67 22022F C9')
assert pc < 275
org(0x120); L('start'); b('31002F AF 32002F 32052F 32072F')
b('3E80 D3F0 3C D3F1 3C D3F2 3C D3F3 3EF1 D3F4')         # banks 0 to 3
b('3AFE03 6F 2601 22022F 3E09 D3F8 3E04 D3F8 ED56 FB')   # the bench's seed; the motor on; IM 1, EI
L('main'); RND(); b('7D E67F 57 E60F 2004 7A C605 57 7A F680 D3F1')     # any bank but the program's at 4000
for _ in range(2):                                       # 64 bytes anywhere in it, then read back
    k = 'x%d' % pc
    RND(); b('55'); RND(); b('7C E62F F640 67 E5 0640'); L(k); b('7D A8 AA 77 23 10', r=k)
    b('E1 0640'); L(k + 'v'); b('7D A8 AA BE C2', 'e2'); b('23 10', r=k + 'v')
RND(); b('7D E677 F601 D3F1 7C D3F4')                    # CPC paging: write one bank, read another
RND(); b('7C E62F F640 67 0620'); L('y'); b('75 7E 83 5F 23 10', r='y'); b('3E81 D3F1 3EF1 D3F4')
b('1E10'); L('p'); RND(); b('7D E60F 6F 2604 4E'); RND(); b('44 ED69 1D 20', r='p')     # 16 OUTs: port from the table, value random
RND(); b('7D E680 F640 D3F7')                            # the picture on, inverse or not
b('AF D380'); RND(); b('7D E687 D381')                   # a PCW Plus video mode
RND(); b('7D F6FE D3AA 0608'); L('z'); b('C5'); RND(); b('7D E60F D3AA 7C D3AB C1 10', r='z'); b('DBA9')   # one sound card, 8 registers; the last read back
b('3A052F E601 C60B D3F8 3A052F E603 FE03 2001 3D C602 D3F8')           # the bleeper on or off; disk to NMI, to INT, to none
b('1E10'); L('q'); RND(); b('7D E60F C610 6F 2604 4E'); RND(); b('44 ED78 1D 20', r='q')    # 16 INs
b('01FC01 ED78 21F0FF 0610'); L('k'); b('7E 23 10', r='k')              # the printer's status; the keyboard in bank 3
b('3AFB03 B7 CA', 'over')                                # the bench sets it when both disks are in
b('3A052F E603 C2', 'over')                              # a sector every fourth pass
b('3A052F 0F0F 57 0F E601 47 5F')                        # D: bit 0 the drive, bit 1 the track (B, E), bits 2 to 4 the sector
PUT('3E0F'); PUT('7A E601'); b('3AFD03 B2 E601 2802 CB23'); PUT('7B')   # SEEK; a 40 track disk in an 80 track drive: twice the steps
L('w'); PUT('3E08'); CALL('get'); b('FE80 28', r='w'); b('5F'); CALL('get'); b('7A E601 F620 BB 20', r='w')
b('210030'); CALL('rd')
b('210030'); L('c'); b('7E EE55 77 23 7C FE32 20', r='c')
b('210030'); CALL('wr'); b('210032'); CALL('rd')         # turned over, written, read again to 3200
b('210030'); L('d'); b('7E CBCC BE C2', 'e3'); b('CB8C 23 7C FE32 20', r='d')
L('over'); b('3A052F 3C 32052F 3E5A D3C5 C3', 'main')     # OUT (C5),5A: a pass is done
L('put'); b('4F E3 E3'); L('pl'); b('DB00 E6C0 FE80 20', r='pl'); b('79 D301 C9')
L('get'); b('E3 E3'); L('gl'); b('DB00 E6C0 FEC0 20', r='gl'); b('DB01 C9')
L('cmd'); CALL('put'); PUT('7A E601'); PUT('78'); PUT('AF'); PUT('7A 0F0F E607 C6C1 5F'); PUT('3E02'); PUT('7B'); PUT('3E2A'); PUT('3EFF')
b('7C C602 5F C9')
L('rd'); b('3E46'); CALL('cmd'); L('r'); CALL('get'); b('77 23 7C BB 20', r='r'); b('18', r='res')
L('wr'); b('3E45'); CALL('cmd'); L('t'); PUT('7E'); b('23 7C BB 20', r='t')
L('res'); CALL('get'); b('E6C0 C2', 'e4'); b('1E06'); L('s'); CALL('get'); b('1D 20', r='s'); b('C9')
for n in (2, 3, 4): L('e%d' % n); b('F3 3E%02X D3C5 18FE' % n)
assert pc < 0x3f0, hex(pc)
org(0x400); b('F5 F6 80 81 81 80 AA AB AA AB FC FD FF A9 AB 81')         # written
b('A9 9F E0 D0 D1 D2 D4 A0 A1 A2 A3 FC FD F8 80 FF')                     # read
for a, n, r in fix:
    if r: assert -128 <= lab[n] - a - 1 < 128, n; mem[a] = (lab[n] - a - 1) & 255
    else: mem[a:a + 2] = lab[n].to_bytes(2, 'little')
open(O + '/ram.hex', 'w').write('\n'.join('%02x' % x for x in mem) + '\n')

s = open('sys/hps_io.sv').read()
i = s.index('module hps_io'); e = s.index('\n);', i) + 3
h = re.sub(r'(?m)^(\s*output)\s+reg\b(.*)$', lambda m: m[1] + ' ' + re.sub(r'\s*=\s*0', '', m[2]), s[i:e])
p = ''.join(l + '\n' for l in s[e:].splitlines() if re.match(r'localparam (DW|AW|VD)\b', l))
assert p.count('localparam') == 3, p
T = 'pcw_lock_tb.'
d = {k: T + k for k in ('ioctl_download ioctl_wr ioctl_addr ioctl_dout ioctl_index status ps2_key ps2_mouse joystick_0 joystick_1 '
     'img_mounted img_size sd_ack sd_buff_addr sd_buff_dout sd_buff_wr').split()}
d.update({k: "'0" for k in ('buttons', 'img_readonly', 'forced_scandoubler', 'gamma_bus[20:0]')})
b_ = ''.join('assign %s = %s;\n' % x for x in d.items())
b_ += ''.join('assign %s%s = %s;\n' % (T, k, k) for k in ('sd_lba', 'sd_rd', 'sd_wr', 'sd_buff_din'))
open(O + '/hps_io.sv', 'w').write(h + '\n' + p + b_ + 'endmodule\n')

# ---- the Z80's netlist behind the VHDL's own port names and defaults
v = re.sub(r'--[^\n]*', '', open(O + '/s/T80pa.vhd').read())
v = re.search(r'(?is)entity T80pa is(.*?)end T80pa;', v).group(1)
ports = re.findall(r"(\w+)\s*:\s*(in|out)\s+std_logic(?:_vector\s*\(\s*(\d+)\s+downto\s+0\s*\))?\s*(?::=\s*(?:'([01])'|(\()))?", v)
hdr = re.search(r'(?is)^module T80pa_nl\s*\((.*?)\);', open(O + '/T80pa.vg').read(), re.M).group(1)
nl = {x.lower(): x for x in re.findall(r'(?:input|output)\s+(?:wire\s+)?(?:\[[^]]*\]\s*)?(\w+)', hdr)}
assert sorted(nl) == sorted(p[0].lower() for p in ports), (nl, ports)
open(O + '/T80pa.sv', 'w').write('module T80pa (\n%s\n);\nT80pa_nl nl (%s);\nendmodule\n' % (
    ',\n'.join('\t%sput wire %s%s%s' % (d, '[%s:0] ' % w if w else '', n, " = 1'b" + one if one else ' = 0' if many else '') for n, d, w, one, many in ports),
    ', '.join('.%s(%s)' % (nl[p[0].lower()], p[0]) for p in ports)))

# ---- both texts: our boot code, and a disk that turns ten times as fast
BOOT = "'{" + ', '.join("8'h%02X" % x for x in mem[:275]) + '};'
FILES = ('PCW.sv rtl/pcw_core.sv rtl/dpram.sv rtl/key_joystick.sv rtl/mouse.sv rtl/amx_mouse.sv rtl/kempston_mouse.sv rtl/u765.sv rtl/boot_loader.sv '
         'rtl/fake_daisy.sv rtl/z80_regset.sv rtl/video_controller.sv rtl/video_sync.sv rtl/bleeper.sv rtl/psg.v rtl/ce_generator.sv rtl/pcw_starter.sv '
         'rtl/edge_det.sv').split()
# ---- upstream's: `reset` as a register, as this board has it, so that both machines start at one clock
RESET = '''reg [1:0] lock_s = 2'b00;
reg       reset = 1'b1;
always @(posedge clk_sys) begin
	lock_s <= {lock_s[0], locked};
	reset  <= RESET | ~lock_s[1] | status[0] | buttons[1];
end'''
EDITS = {'PCW.sv': [('wire reset = RESET | ~locked | status[0] | buttons[1];', RESET, 1),
                    ("assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;", '', 1)],
         'rtl/pcw_core.sv': [("logic [11:0] speaker = 'b0;", 'logic [11:0] speaker;', 1),      # a start value beside an assign
                              # this board's correction of the disk controller's bus at 8 MHz, else the two differ there
                              ('wire fdc_slow   = overclock[1];', 'wire fdc_slow   = |overclock;', 1)],
         'rtl/sdram.sv': [('inout  reg [15:0] SDRAM_DQ,', 'inout      [15:0] SDRAM_DQ,', 1), ("SDRAM_DQ <= 16'bZ;", 'dq_e <= 0;', 1),
                          ('SDRAM_DQ <= {new_data[7:0], new_data[7:0]};', '{dq_e, dq_o} <= {1\'b1, new_data[7:0], new_data[7:0]};', 1),
                          ('assign SDRAM_CKE  = 1;', "assign SDRAM_CKE  = 1; reg dq_e = 0; reg [15:0] dq_o; assign SDRAM_DQ = dq_e ? dq_o : 16'bZ;", 1)]}
for side, src, files in (('up', UP, FILES + ['rtl/sdram.sv']), ('a5', '.', FILES)):
    os.makedirs('%s/%s/rtl' % (O, side), exist_ok=True)
    for f in files:
        t = open(src + '/' + f, encoding='latin-1', newline='').read().replace('\r', '')
        if ('MISTER_DE25' in t) and side == 'up': sys.exit("pcw_lock.py: %s/%s is not upstream's text" % (src, f))
        if side == 'up':
            for old, new, n in EDITS.get(f, ()):
                if t.count(old) != n: sys.exit('pcw_lock.py: %s: %r is there %d times' % (f, old, t.count(old)))
                t = t.replace(old, new)
        if f == 'rtl/boot_loader.sv':
            t, n = re.subn(r"(mem_[89])\s*=\s*'\{\s*8'h[^}]*\};", lambda m: m[1] + ' = ' + BOOT, t); assert n == 2, n
        if f == 'rtl/pcw_core.sv':
            t, n = re.subn(r"(?m)^(\s*)u765 u765$", r"\1u765 #(.CYCLES(20'd400)) u765", t); assert n == 1, n
        open('%s/%s/%s' % (O, side, f), 'w', encoding='latin-1').write(t)
