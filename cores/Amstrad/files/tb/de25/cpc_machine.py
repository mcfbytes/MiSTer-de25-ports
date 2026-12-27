#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/cpc_machine.sh. OUT/rom.hex: a test program of our own in the shape of the main ROM file (page 0 the lower
# ROM, page 1 the upper one). OUT/hps_io.sv: the ports of sys/hps_io.sv, driven by the bench. usage: cpc_machine.py OUT
import random, re, sys
O = sys.argv[1]
rom = bytearray(0x8000); rom[0x4000:] = random.Random(5).randbytes(0x4000)
lab, fix, pc = {}, [], 0
def org(a): global pc; pc = a
def L(n): lab[n] = pc
def b(s, j=None, r=None):   # opcode bytes; j: a 16-bit label; r: a relative one
    global pc
    for x in bytes.fromhex(s): rom[pc] = x; pc += 1
    if j: fix.append((pc, j, 0)); pc += 2
    if r: fix.append((pc, r, 1)); pc += 1
org(0); b('F3 31F0BF C3', 'start')                       # DI; LD SP,BFF0; JP start
org(0x38); b('F5 3A00BF 3C 3200BF F1 FB C9')             # interrupt: INC (BF00)
org(0x100); L('start'); b('01897F ED49')                 # gate array: mode 1, lower ROM on, upper ROM off
b('0182F7 ED49 0100F6 ED49')                                # 8255: port C out, 0: the tape motor off, or `fast` has no effect
b('21', 'crtc'); b('1600')                               # HL = table, D = register
L('c'); b('06BC ED51 7E 06BD ED79 23 14 7A FE0E 20', r='c')
b('210040'); L('f'); b('7D AC C635 77 23 7C FE42 20', r='f')            # 4000-41FF: a pattern of the address
b('210040'); L('v'); b('7D AC C635 BE C2', 'e1'); b('23 7C FE42 20', r='v')
b('210040 112381 010002 EDB0 210040 112381')                            # LDIR to an odd address
L('w'); b('1A BE C2', 'e2'); b('23 13 7C FE42 20', r='w')
b('01C47F ED49 3E5A 320040 01C07F ED49 3A0040 FE75 C2', 'e3')           # bank 4 and bank 1 at 4000
b('01C47F ED49 3A0040 FE5A C2', 'e3'); b('01C07F ED49')
b('01817F ED49 0100DF ED49 2100C0 0600 AF'); L('s'); b('86 23 10', r='s')   # sum of 256 bytes of the upper ROM
b('FE%02X C2' % (sum(rom[0x4000:0x4100]) & 255), 'e4'); b('01897F ED49')
b('AF 3200BF ED56 FB'); L('i'); b('76 3A00BF FE04 38', r='i')           # four interrupts
b('F3 015AEF ED49 18FE')                                                # OUT (EF..),5A: passed
for n in (1, 2, 3, 4): L('e%d' % n); b('F3 01%02XEF ED49 18FE' % n)     # OUT (EF..),n: test n failed
L('crtc'); b('3F 28 2E 8E 26 00 19 1E 00 07 00 00 30 00')               # the firmware's values
for a, n, r in fix:
    if r: rom[a] = (lab[n] - a - 1) & 255; assert -128 <= lab[n] - a - 1 < 128
    else: rom[a:a + 2] = lab[n].to_bytes(2, 'little')
open(O + '/rom.hex', 'w').write('\n'.join('%02x' % x for x in rom) + '\n')
s = open('sys/hps_io.sv').read()
i = s.index('module hps_io'); e = s.index('\n);', i) + 3
h = re.sub(r'(?m)^(\s*output)\s+reg\b(.*)$', lambda m: m[1] + ' ' + re.sub(r'\s*=\s*0', '', m[2]), s[i:e])
p = ''.join(l + '\n' for l in s[e:].splitlines() if re.match(r'localparam (DW|AW|VD)\b', l))
assert p.count('localparam') == 3, p
d = {'ioctl_download': 'dl', 'ioctl_wr': 'dl_wr', 'ioctl_addr': 'dl_addr', 'ioctl_dout': 'dl_data', 'status': 'status', 'ioctl_index': "16'd0"}
for x in ('ps2_key', 'ps2_mouse', 'buttons', 'joystick_0', 'joystick_1', 'img_mounted', 'img_size', 'img_readonly', 'sd_ack', 'sd_buff_addr',
          'sd_buff_dout', 'sd_buff_wr', 'forced_scandoubler'): d[x] = "'0"
b = ''.join('assign %s = %s;\n' % (k, v if v[0] in "'1" else 'cpc_machine_tb.' + v) for k, v in d.items())
b += 'assign cpc_machine_tb.dl_wait = ioctl_wait;\n'
open(O + '/hps_io.sv', 'w').write(h + '\n' + p + b + 'endmodule\n')
