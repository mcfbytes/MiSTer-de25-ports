#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/tsconf_lock.sh. usage: tsconf_lock.py OUT UPSTREAM
# OUT/rom.hex, gs.hex, dxx.hex: programs of our own for the main Z80, General Sound's Z80 and the TR-DOS page, in the ROMs' places.
# OUT/hps_io.sv: the ports of sys/hps_io.sv, driven by the bench. OUT/up: upstream's files from the directory UPSTREAM, with the
# few edits that Verilator needs to read them (each counted). OUT/up.f, OUT/de25.f: the two file lists.
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O, UP = sys.argv[1:3]

class Asm:
    def __init__(self, n): self.m, self.lab, self.fix, self.pc, self.used = bytearray(n), {}, [], 0, set()
    def org(self, a): self.pc = a
    def L(self, n): assert n not in self.lab, n; self.lab[n] = self.pc
    def b(self, s, j=None, r=None):   # opcode bytes; j: a 16-bit label; r: a relative one
        for x in bytes.fromhex(s): assert self.pc not in self.used, hex(self.pc); self.used.add(self.pc); self.m[self.pc] = x; self.pc += 1
        if j: self.fix.append((self.pc, j, 0)); self.pc += 2
        if r: self.fix.append((self.pc, r, 1)); self.pc += 1
    def end(self):
        for a, n, r in self.fix:
            if r: assert -128 <= self.lab[n] - a - 1 < 128, n; self.m[a] = (self.lab[n] - a - 1) & 255
            else: self.m[a:a + 2] = self.lab[n].to_bytes(2, 'little')
RND = '7C 1F 7D 1F AC 67 7D 1F 7C 1F AD 6F AC 67'   # HL = the next of 65535 numbers, A = H

ay = lambda *rv: ['FDFF%02X FDBF%02X' % x for x in rv]
fm = lambda c: [(0x30 + c + o, 1) for o in (0, 4, 8, 12)] + [(0x40 + c + o, 8) for o in (0, 4, 8, 12)] + [(0x50 + c + o, 0x1f) for o in (0, 4, 8, 12)] + \
    [(0x80 + c + o, 0x0f) for o in (0, 4, 8, 12)] + [(0xa4 + c, 0x22 + c), (0xa0 + c, 0x69), (0xb0 + c, 7)]
o3 = lambda b_, *rv: ['%02X00%02X %02X00%02X' % (0xc4 + b_, r, 0xc5 + b_, v) for r, v in rv]
TONE = []                                                          # port low, port high, value
for chip in (0xf8, 0xf9):                                          # both YM2203s, FM on: a tone, an envelope and noise, then FM
    TONE += ['FDFF%02X' % chip] + ay((0, 0x40), (1, 1), (2, 0x90), (6, 5), (7, 0x28), (8, 0x0f), (9, 0x1f), (10, 0x0c), (11, 0x40), (12, 0), (13, 0x0e))
    TONE += ay(*fm(chip & 1), (0x28, 0), (0x28, 1), (0x28, 0xf0), (0x28, 0xf1))
TONE += o3(2, (5, 1), (0x20, 1), (0x40, 0x10), (0x60, 0xf0), (0x80, 0x77), (0x23, 1), (0x43, 0), (0x63, 0xf0), (0x83, 0x77), (0xa0, 0x98), (0xc0, 0x31), (0xb0, 0x31))
TONE += o3(0, (0x20, 1), (0x40, 0x10), (0x60, 0xf0), (0x80, 0x77), (0x23, 1), (0x43, 0), (0x63, 0xf0), (0x83, 0x77), (0xa0, 0x98), (0xc0, 0x31), (0xb0, 0x31), (0xbd, 0x20), (0xbd, 0x3f))
TONE += ['FFFF%02X FFFE%02X' % x for x in ((0x1c, 1), (0, 0xff), (1, 0xa5), (8, 0x80), (0x10, 0x35), (0x14, 3), (0x15, 1), (0x16, 1), (0x18, 0x82))]
TONE += ['AF06E0', 'AF1630', 'AF1738', 'AF1840', 'AF1948', 'FB00%02X' % 0x55]      # tiles and sprites on, from pages of noise
NTONE = sum(len(bytes.fromhex(x)) for x in TONE) // 3; assert NTONE < 256, NTONE

# ---- the main Z80. RAM page 2 (8000-BFFF) is the program's own: SP BFF0; B000 counters; B002 random; B010 marks
z = Asm(0x4000); b, L = z.b, z.L
AF = lambda reg, val: b('01AF%02X 3E%02X ED79' % (reg, val))      # XT register = value
CALLR = lambda: b('CD', 'rnd')
z.org(0); b('F3 C3', 'start')
z.org(0xa0); L('rnd'); b('2A02B0 ' + RND + ' 2202B0 C9')
for k, a in enumerate((0x70, 0x80, 0x90)):                        # frame, line, DMA interrupts: counters B020, B022, B024
    z.org(a); b('E5 2A%02XB0 23 22%02XB0 E1 FB C9' % (0x20 + 2 * k, 0x20 + 2 * k))
z.org(0x2fb); b('9000 8000 7000')                                 # vectors FB, FD, FF
z.org(0x310); L('start'); b('31F0BF 3E02 ED47 ED5E')              # I = 2, IM 2
b('3AFF3F 6F 26A5 2202B0')                                        # the bench's seed is in 3FFF
b('210000 2220B0 2222B0 2224B0 2230B0')
b('210091 36C9')                                                  # 9100: RET
AF(0x20, 0x02); AF(0x2A, 0x05); AF(0x15, 0x00); AF(0x21, 0x04)    # 14 MHz; frame, line and DMA interrupts
b('01F7EF 3E80 ED79')                                             # EFF7: the clock's ports on
b('01EFC7 3E03 ED79 01EFC0 ED78')                                 # ZiFi: clear the FIFOs, API on
L('main'); b('FB')
# 1. CPU speed and cache, pages at 4000 and C000 (never 2), then RAM written and read back
CALLR(); b('7D E607 F608 6F 260D 7E 01AF20 ED79')
CALLR(); b('E607 3D F605 01AF2A ED79')      # the line interrupt in every second round: it takes half the CPU's time
CALLR(); b('E60F F610 01AF11 ED79'); CALLR(); b('E61F F620 01AF13 ED79')   # pages 10 to 3F; the DMA writes above
for _ in range(3):
    k = 'x%d' % z.pc
    CALLR(); b('5D'); CALLR(); b('7C F640 E6C0 57')   # DE = 40xx or C0xx
    b('7C E63F B2 67 7D E6C0 6F E5 0640'); L(k); b('7D A8 AB 77 23 10', r=k)
    b('E1 0640'); L(k + 'v'); b('7D A8 AB BE C2', 'e1'); b('23 10', r=k + 'v')
# 2. the XT registers: 24 of the table's, any value
b('1E18'); L('p'); CALLR(); b('7D E61F 6F 260C 46'); CALLR(); b('0EAF ED69 1D 20', r='p')
# 3. the palette and the sprite file through FMADDR: 64 words anywhere in both
AF(0x11, 0x20); AF(0x15, 0x14); CALLR(); b('E603 F640 57 7D E680 5F D5'); b('E1 0680'); L('fm'); b('E5 C5'); CALLR(); b('C1 E1 77 23 10', r='fm')
AF(0x15, 0x00)
# 4. a DMA: the source anywhere, the destination in pages 40 to FF; not started when one is still running
b('01AF27 ED78 17 38', r='nodma')
for reg in (0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x26): CALLR(); b('01AF%02X ED69' % reg)
CALLR(); b('F640 01AF1F ED79'); CALLR(); b('E603 01AF28 ED79')
CALLR(); b('7D E607 6F 260D 5E'); CALLR(); b('7D E678 B3 01AF27 ED79 2130B0 34')
L('nodma')
# 5. a tone from every sound chip, then random writes: 40 OUTs, 16 INs
b('210010 06%02X' % NTONE); L('tn'); b('C5 4E 23 46 23 7E 23 ED79 00 00 00 00 C1 10', r='tn')
b('1E28'); L('s'); CALLR(); b('7D E63F 6F 260E 4E'); CALLR(); b('44 ED69 1D 20', r='s')
b('1E08'); L('t'); CALLR(); b('7D E61F 87 6F 260F 4E 23 46'); CALLR(); b('ED69 1D 20', r='t')
b('1E10'); L('q'); CALLR(); b('7D E60F C680 6F 260F 4E'); CALLR(); b('44 ED78 2132B0 86 77 1D 20', r='q')
# 6. General Sound: two bytes to B3, one to BB, the answers; 7. the clock's registers and CMOS; 8. ZiFi
CALLR(); b('7D D3B3 7C D3BB DBB3 57 DBBB 82 2133B0 86 77')
for w in (1, 1, 0, 0):
    CALLR(); b('7D FE0E 3802 FE00 01F7DF ED79 01F7BF'); b('7C ED79' if w else 'ED78 2134B0 86 77')
b('3EF0 01F7DF ED79 01F7BF 3E02 ED79 ED78 2134B0 86 77 ED78 2134B0 86 77')     # register F0: 2 enables the scan codes
CALLR(); b('3E0C 01F7DF ED79 01F7BF ED69')                        # register C, bit 0, clears their FIFO
b('3A31B0 E603 01EFC7 ED79')                                      # nothing, clear one FIFO, the other, both
CALLR(); b('7D 01EF20 ED79 01EFC1 ED78 57 01EFC0 ED78 82 01EF30 57 ED78 82 2135B0 86 77')
# 9. TR-DOS: ROM map on, page 3D runs from its own RAM, back through 9100
AF(0x21, 0x01); b('CD003D 3A10B0 FE77 C2', 'e2'); AF(0x21, 0x04)
# 10. every fourth round: an SD sector by the CPU, turned over, written, read again through DMA
b('2131B0 34 7E E603 C2', 'over'); b('CD', 'sd')
L('over'); b('3E5A 015555 ED79 C3', 'main')
for n in range(1, 7): L('e%d' % n); b('F3 3E%02X 015555 ED79 18FE' % n)

# ---- the SD card (Z-controller: 77 control, 57 data)
L('cs1'); b('3E03 D377 3EFF D357 00 DB57 C9')                     # card off, eight clocks
L('cmd'); b('3E01 D377 3EFF D357 00 DB57 79 D357 00 7A D357 00 7B D357 00 7C D357 00 7D D357 00 3E95 D357 0600')   # C, arg DEHL
L('cr'); b('DB57 FEFF C0 10', r='cr'); b('C3', 'e3')
L('tok'); b('110000'); L('tk'); b('DB57 FEFE C8 1B 7A B3 20', r='tk'); b('C3', 'e4')
L('sd'); b('F3')                                                  # no other DMA may use the SPI: wait
L('sw'); b('01AF27 ED78 17 38', r='sw'); AF(0x20, 0x02)
b('CD', 'cs1'); b('110000 210000 0E40 CD', 'cmd'); b('FE01 C2', 'e3')
b('0E77 CD', 'cmd'); b('0E69 210000 110040 CD', 'cmd'); b('FE00 C2', 'e3')
b('3A31B0 0F0F E61F 6F 2600 110000 2236B0 0E51 CD', 'cmd'); b('FE00 C2', 'e3'); b('CD', 'tok')
b('2100A0 0E57 0600 EDB2 EDB2')                                   # INIR, 512 bytes to A000
b('DB57 DB57 CD', 'cs1')
b('2100A0'); L('c'); b('7E EE55 77 23 7C FEA2 20', r='c')
b('2A36B0 110000 0E58 CD', 'cmd'); b('FE00 C2', 'e3'); b('3EFF D357 00 3EFE D357 00')
b('2100A0 0E57 0600 EDB3 EDB3 3EFF D357 00 D357 00 DB57 00 DB57 110000'); L('w'); b('DB57 FEFF 28', r='wd'); b('1B 7A B3 20', r='w'); b('C3', 'e5')
L('wd'); b('CD', 'cs1')
b('2A36B0 110000 0E51 CD', 'cmd'); b('FE00 C2', 'e3'); b('CD', 'tok')
for reg, v in ((0x1D, 0), (0x1E, 0x22), (0x1F, 2), (0x26, 255), (0x28, 0), (0x27, 2)): AF(reg, v)      # DMA, SPI to RAM: page 2, 2200 = A200
L('sx'); b('01AF27 ED78 17 38', r='sx')
b('00 DB57 CD', 'cs1'); b('2100A0'); L('d'); b('7E CBCC BE C2', 'e6'); b('CB8C 23 7C FEA2 20', r='d')
b('213AB0 34 FB C9')
assert z.pc < 0xc00, hex(z.pc)
# tables. 0C00: XT registers (no FMADDR, RAMPAGE, MEMCONF, SYSCONF, DMA start, FDDVIRT). 0D00: DMA devices. 0E00: ports of a random B
z.org(0xc00); b('00 01 02 03 04 05 06 07 0F 40 41 42 43 44 45 46 47 16 17 18 19 22 23 24 00 06 07 25 01 16 19 06')
z.org(0xd00); b('01 81 06 04 84 85 01 84 06 02 06 02 01 05 00 06')
z.org(0xe00); b('C4 C5 C6 C7 C4 C5 C6 C7 FE FB FF FF 0F 1F 4F 5F FE FB FF FF C4 C5 C6 C7 B3 FE FF FF C4 C5 C6 C7')
b('C4 C5 C6 C7 C4 C5 C6 C7 FE FB FF FF 0F 1F 4F 5F FE FB FF FF C4 C5 C6 C7 B3 FE FF FF C4 C5 C6 C7')
z.org(0xf00)                                                       # low, high: AY and FM address and data, SAA1099
b('FDFF FDBF FDFF FDBF FDFF FDBF FFFF FFFE FDFF FDBF FDFF FDBF FFFF FFFE FFFF FFFE FDFF FDBF FDFF FDBF FFFF FFFE FFFF FFFE FDFF FDBF FDFF FDBF FDFF FDBF FFFF FFFE')
z.org(0xf80); b('FE FE DF 1F FD C4 B3 BB FE DF 1F FD C4 57 FF EF')
z.org(0x1000); b(''.join(TONE)); assert z.pc < 0x3d00
# the same text in page 3D00 of the ROM and in the TR-DOS RAM, but for the mark: 11 here is error 2
z.org(0x3d00); b('3E11 3210B0 C30091'); z.end()
rom = bytes(z.m) * 4
dxx = bytearray(256); dxx[0:8] = bytes.fromhex('3E773210B0C30091')

# ---- General Sound: RAM read back in every page, samples to the four channels, volumes, the two mailboxes, its interrupt
g = Asm(0x8000); b, L = g.b, g.L
g.org(0); b('F3 C3', 'gst'); g.org(0x38); b('F5 3A0060 3C 320060 3A0161 3A0262 3A0363 F1 FB C9')
g.org(0x60); L('grnd'); b('2A0050 ' + RND + ' 220050 C9')
g.org(0x100); L('gst'); b('31005F 215AA5 220050 AF 320060 ED56 FB')
L('gm'); b('CD', 'grnd'); b('E63E F602 D300 5D 7C F680 67 57 E5 D5 0640'); L('gw'); b('7D A8 AB 77 23 7C B7 2002 2680 10', r='gw')
b('D1 E1 0640'); L('gv'); b('7D A8 AB BE C2', 'gerr'); b('23 7C B7 2002 2680 10', r='gv')
b('CD', 'grnd'); b('D306 7D D307 CD', 'grnd'); b('D308 7D D309 E63F F660 67 6E 7C EE02 67 6E')
b('CD', 'grnd'); b('7C E61F F660 57 5D 7D 12')                       # a sample somewhere at 6000 to 7FFF
b('DB04 07 3006 DB02 D303 1800 DB04 0F 3006 DB01 D305 D303 C3', 'gm')
L('gerr'); b('76 18FD'); g.end()

def hexf(n, m): open(O + '/' + n, 'w').write('\n'.join('%02x' % x for x in m) + '\n')
hexf('rom.hex', rom); hexf('gs.hex', g.m); hexf('dxx.hex', dxx)
open(O + '/gerr', 'w').write('%d' % g.lab['gerr'])

# ---- hps_io
s = open('sys/hps_io.sv').read()
i = s.index('module hps_io'); e = s.index('\n);', i) + 3
h = re.sub(r'(?m)^(\s*output)\s+reg\b(.*)$', lambda m: m[1] + ' ' + re.sub(r'\s*=\s*0', '', m[2]), s[i:e])
p = ''.join(l + '\n' for l in s[e:].splitlines() if re.match(r'localparam (DW|AW|VD)\b', l))
assert p.count('localparam') == 3, p
T = 'tsconf_lock_tb.'
d = {k: T + k for k in ('ioctl_download ioctl_wr ioctl_addr ioctl_dout ioctl_index status ps2_key ps2_mouse ps2_mouse_ext joystick_0 '
     'joystick_1 img_mounted img_size sd_ack sd_buff_addr sd_buff_dout sd_buff_wr RTC uart_mode').split()}
d.update({k: "'0" for k in ('buttons', 'img_readonly', 'forced_scandoubler', 'gamma_bus[20:0]')})
t = ''.join('assign %s = %s;\n' % x for x in d.items())
t += ''.join('assign %s%s = %s;\n' % (T, k, k) for k in ('sd_rd', 'sd_wr')) + ''.join('assign %s%s = %s[0];\n' % (T, k, k) for k in ('sd_lba', 'sd_buff_din'))
open(O + '/hps_io.sv', 'w').write(h + '\n' + p + t + 'endmodule\n')

# ---- the two file lists. Shared: sys/ as this board reads it (video_mixer.sv's other text names nets of a generate block)
F = [x.value for x in qfiles.parse('TSConf_DE25.qsf') if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
SYS = ['sys/' + x for x in ('video_freak.sv', 'video_mixer.sv', 'video_freezer.sv', 'gamma_corr.sv', 'scandoubler.v', 'hq2x.sv', 'math.sv')]
rtl = [f for f in F if f.startswith('rtl/')] + ['TSConf.sv']
assert len(rtl) > 100 and all(f in F for f in SYS + ['TSConf.sv'])
OWN = [f for f in F if f.startswith('de25/rtl/')]
def edit(f, src, dst, edits):
    t = open(src, encoding='latin-1', newline='').read().replace('\r', '')
    for old, new, n in edits:
        if t.count(old) != n: sys.exit('tsconf_lock.py: %s: %r is there %d times, not %d' % (f, old, t.count(old), n))
        t = t.replace(old, new)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    open(dst, 'w', encoding='latin-1').write(t)
    return t
OPEN = '.WAIT_n(1\'b1), .NMI_n(1\'b1), .BUSRQ_n(1\'b1), .R800_mode(1\'b0), .DIRSet(1\'b0), .DIR(212\'d0),'   # the VHDL's defaults
EDITS = {
    'TSConf.sv': [('reset_timeout <= 10000000;', 'reset_timeout <= 20000;', 1)],    # the reset after a mounted image, 119 ms: shorter in both texts
    'rtl/tsconf.v': [('  T80pa CPU\n  (\n', '  T80pa CPU\n  (\n' + OPEN + '\n', 1)],
    'rtl/sound/gs.v': [('T80pa CPU\n(\n', 'T80pa CPU\n(\n.CEN_n(1\'b1), .OUT0(1\'b0), ' + OPEN + '\n', 1)],
    'rtl/dram/sdram.v': [('inout  reg [15:0] SDRAM_DQ', 'inout [15:0] SDRAM_DQ', 1),    # a register on an inout, which Verilator cannot
        ('reg [2:0] sdr_cmd;\n', 'reg [2:0] sdr_cmd = 3\'b111;\nreg [15:0] dqo; reg dqe = 0; assign SDRAM_DQ = dqe ? dqo : 16\'hzzzz;\n', 1),
        ("SDRAM_DQ <= {16{1'bZ}};", 'dqe <= 0;', 1), ('SDRAM_DQ <= port1_di;', 'begin dqo <= port1_di; dqe <= 1; end', 1),
        ('SDRAM_DQ <= port2_di;', 'begin dqo <= port2_di; dqe <= 1; end', 1)]}
up = []
for f in rtl:
    if 'MISTER_DE25' in edit(f, UP + '/' + f, O + '/up/' + f, EDITS.get(f, ())): sys.exit("tsconf_lock.py: %s/%s is not upstream's text" % (UP, f))
    up.append(O + '/up/' + f)
edit('dpram', UP + '/rtl/dram/dpram.v', O + '/up/rtl/dram/dpram.v', ()); up.append(O + '/up/rtl/dram/dpram.v')
edit('sd_card', 'sys/sd_card.sv', O + '/up/sd_card.sv', ()); up.append(O + '/up/sd_card.sv')
edit('TSConf.sv', 'TSConf.sv', O + '/ed/TSConf.sv', EDITS['TSConf.sv'])
sysf = []
for f in SYS:
    d_ = O + '/sys/' + os.path.basename(f); os.makedirs(O + '/sys', exist_ok=True)
    open(d_, 'w').write('`define MISTER_DE25 1\n' + open(f).read()); sysf.append(d_)
open(O + '/sys/undef.sv', 'w').write('`undef MISTER_DE25\n')
open(O + '/up.f', 'w').write('\n'.join(sysf + [O + '/sys/undef.sv'] + up) + '\n')
open(O + '/de25.f', 'w').write('\n'.join(SYS + ['sys/sd_card.sv'] + OWN + rtl[:-1] + [O + '/ed/TSConf.sv']) + '\n')
