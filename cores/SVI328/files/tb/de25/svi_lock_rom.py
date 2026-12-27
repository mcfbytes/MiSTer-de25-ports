#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/svi_lock.sh. usage: svi_lock_rom.py SEED OUTDIR
# OUTDIR/rom: a Z80 test program of our own in the BASIC ROM's place. It calls random routines for ever: VDP, PSG, PPI and keyboard,
# memory banks and cartridge, disk sectors read and written, a tape written bit by bit, a tape read, the 80-column card.
# Also cart (32 KB), mega (128 KB, the program in each 16 KB page), chars (boot1.rom), tape (CAS blocks), diska, diskb.
import os, random, sys
seed, O = int(sys.argv[1]), sys.argv[2]
R = random.Random(seed)
rom = bytearray(R.randrange(256) for _ in range(0x8000)); lab, fix, pc = {}, [], 0
def org(a): global pc; pc = a
def L(n): assert n not in lab, n; lab[n] = pc
def b(s, j=None, r=None):   # opcode bytes; j: a 16-bit label; r: a relative one
    global pc
    for x in bytes.fromhex(s): rom[pc] = x; pc += 1
    if j: fix.append((pc, j, 0)); pc += 2
    if r: fix.append((pc, r, 1)); pc += 1
RND = lambda: b('CD', 'rnd')                                # HL = the next of 65535 numbers, A = H
SUM = lambda: b('CD', 'sum')                                # A into the running sum at C002, written back at C004+
org(0); b('F3 C3', 'start')
org(0x38); b('F5 DB85 E5 2A00C0 23 2200C0 E1 F1 FB C9')     # interrupt: reads the VDP's status, counts at C000
org(0x60); L('rnd'); b('2A06C0 7C 1F 7D 1F AC 67 7D 1F 7C 1F AD 6F AC 67 2206C0 C9')
L('sum'); b('E5 2A02C0 85 6F 7C CE00 07 AD 67 2202C0 E1 C9')
L('psg'); b('F5 7A D388 F1 D38C C9')                        # PSG register D = A
L('start'); b('3100F0 210000 2200C0 2202C0 21'); rom[pc:pc + 2] = bytes([seed & 255 | 1, 0xA5]); pc += 2; b('2206C0 AF 3208C0')
b('3E92 D397 3E10 D396')                                    # PPI: A and B in, C out; the motor off
b('160F3EFF CD', 'psg'); b('16073EB8 CD', 'psg')            # port B an output, all banks as after a reset: the value first
for r in (8, 9, 10): b('16%02X3E0F CD' % r, 'psg')
for r in range(6): b('16%02X3E%02X CD' % (r, 0x40 if r % 2 == 0 else 1), 'psg')
for r, v in enumerate((0, 0xE0, 6, 0x80, 0, 0x36, 7, 4)): b('3E%02X D381 3E%02X D381' % (v, 0x80 | r))
for r, v in enumerate((107, 80, 88, 8, 38, 5, 24, 30, 0, 7, 0x60, 7, 0, 0, 0, 5)): b('3E%02X D350 3E%02X D351' % (r, v))
b('21', 'lowbank'); b('1100D0 01'); rom[pc:pc + 2] = b'\x00\x01'; pc += 2; b('EDB0')      # the routine that runs from RAM, to D000
b('ED56 FB')
L('main'); RND(); b('E61F 87 6F 2600 11', 'table'); b('19 7E 23 66 6F 11', 'main'); b('D5 E9')

L('vwr'); RND(); b('F3 7D D381 7C E63F F640 D381 FB 0620'); L('vw1'); RND(); b('D380 10', r='vw1'); b('C9')
L('vrd'); RND(); b('F3 7D D381 7C E63F D381 FB 0610'); L('vr1'); b('E3 E3 DB84'); SUM(); b('10', r='vr1'); b('C9')
L('vreg'); RND(); b('E607 4F 45 79 B7 78 20', r='vg0'); b('E602 18', r='vg2')      # register C = B; display and interrupt stay on
L('vg0'); b('79 3D 78 20', r='vg2'); b('E61B F6E0'); L('vg2'); b('F3 D381 79 F680 D381 FB C9')
L('snd'); RND(); b('E60F FE0E D0 57 FE07 7D 20', r='sn1'); b('E63F F680'); L('sn1'); b('CD', 'psg')
RND(); b('E60F D388 DB90'); SUM(); b('C9')
L('keys'); RND(); b('E68F 4F 3A08C0 E670 B1 D396 0604'); L('ke1'); b('DB99'); SUM(); b('DB98'); SUM(); b('10', r='ke1'); b('C9')
L('ppi'); RND(); b('3208C0 D396 DB9A'); SUM(); b('C9')      # motor, tape bit, sound bits
L('ram'); b('0608'); L('ra1'); RND(); b('7C E607 F6C0 67 7D F610 6F 7E'); SUM(); b('77 23 77 2B 7E'); SUM(); b('10', r='ra1'); b('C9')
L('upper')                                                  # another bank above 8000: no stack, no interrupts
RND(); b('F3 0EFB CB4F 28', r='up1'); b('0EEF'); L('up1'); b('3E0F D388 79 D38C 7C F680 67 0610')
L('up2'); b('7D A8 AC 77 23 10', r='up2'); b('0610'); L('up3'); b('2B 7E AA 57 10', r='up3'); b('3E0F D388 3EFF D38C FB 7A'); SUM(); b('C9')
L('low'); RND(); b('E603 0EFD FE01 38', r='lo1'); b('0EF7 28', r='lo1'); b('0EFE'); L('lo1'); b('CD00D0 C0')   # Z: our cartridge is in
L('cart')                                                   # its first bytes are this program, so this routine may run from it
RND(); b('F3 E6C0 F63E 4F 3E0F D388 79 D38C 0610 1600'); L('ca1'); b('7E 82 57 7C C62B 67 10', r='ca1')
b('3E0F D388 3EFF D38C FB 7A'); SUM(); b('C9')
L('tread'); b('3A08C0 E6CF 3208C0 D396 0620'); L('tr1'); b('DB98'); SUM(); b('10', r='tr1'); b('C9')
# the tape recorder, every fourth call (counted through resets): 8 x 55, 7F, then 10 random bytes with start bits; about 740 or 1490 clocks a half
L('half'); b('3A08C0 AA D396 3208C0 C5 0637 CB41 20', r='ha1'); b('066C'); L('ha1'); b('10', r='ha1'); b('C1 C9')
L('bit'); b('1620 CD', 'half'); b('C3', 'half')             # C bit 0: the bit; the output is low between bits
L('byte'); b('5F 0608'); L('by1'); b('CB03 7B E601 4F D5 CD', 'bit'); b('D1 10', r='by1'); b('C9')
L('save'); b('3A09C0 3C 3209C0 E603 C0 3A08C0 E68F 3208C0 D396')
b('0609'); L('sv1'); b('C5 3E55 CD', 'byte'); b('C1 10', r='sv1'); b('3E7F CD', 'byte')
b('060A'); L('sv2'); b('C5 0E00 CD', 'bit'); RND(); b('CD', 'byte'); b('C1 10', r='sv2'); b('C9')
L('crtc'); RND(); b('E607 C60A FE10 38', r='cr0'); b('D606'); L('cr0'); b('4F FE0C 7D 20', r='cr1'); b('E607'); L('cr1'); b('5F 79 D350 7B D351 DB51'); SUM(); b('3E0E D350 DB51'); SUM(); b('C9')
L('col80'); b('F3 3E01 D358'); RND(); b('7C E607 F6F0 67 0618'); L('c81'); b('7D A8 77 7E AA 57 23 7C E6F7 67 10', r='c81')
b('AF D358 FB 7A'); SUM(); b('C9')
# a sector: drive, side and track at random; read to E000, half the time changed and written, and the side moved meanwhile.
# The motor off first: in tape turbo the controller, which looks every 24 clocks, misses the CPU's short strobes (upstream too)
L('disk'); b('3A08C0 F610 3208C0 D396'); RND(); b('4F E601 3C F60C D334 79 E602 D338 320CC0 7D E67F 320BC0 AF 320AC0')
b('79 E604 D333 3E10 CD', 'cmd')                            # SEEK to track 0 or 4
RND(); b('E60F 3C D332 3E80 CD', 'cmd')
b('CB47 C8 2110E0 7E EE5A 77 3E01 320AC0 3EA0')             # into the write
# a command in A; C00A: it writes; C00B: the turn of the wait at which the side latch moves. Returns A = random
L('cmd'); b('D330 2100E0 110000 0E33')
L('cm1'); b('DB34 07 38', r='cm9'); b('07 38', r='cm2'); b('13 7A FE08 28', r='cma'); b('B7 20', r='cm1')
b('3A0BC0 BB 20', r='cm1'); b('3A0CC0 EE02 320CC0 D338 18', r='cm1')
L('cma'); b('3ED0 D330 18', r='cm9')                        # no end in sight: FORCE INTERRUPT
L('cm2'); b('110001 3A0AC0 B7 20', r='cm3'); b('EDA2 18', r='cm1'); L('cm3'); b('EDA3 18', r='cm1')
L('cm9'); b('DB30'); SUM(); b('DB31'); SUM(); RND(); b('C9')
L('halt'); b('FB 76 C9')
L('alu'); b('C3', 'alu0')
L('table')
T = ['vwr', 'vwr', 'vrd', 'vreg', 'snd', 'snd', 'keys', 'keys', 'ppi', 'ram', 'ram', 'upper', 'upper', 'low', 'low', 'low', 'tread', 'tread', 'save', 'crtc',
     'col80', 'col80', 'disk', 'disk', 'crtc', 'halt', 'alu', 'alu', 'crtc', 'upper', 'snd', 'ram']
assert len(T) == 32
for n in T: fix.append((pc, n, 0)); pc += 2
L('alu0'); b('F5 C5 D5 2110C1')
def simple():
    k, r, s = R.randrange(9), R.choice([0, 1, 2, 3, 7]), R.choice([0, 1, 2, 3, 6, 7])
    return ([0x80 | R.randrange(8) << 3 | s] if k < 3 else [0x40 | r << 3 | s] if k == 3 else [0x06 | r << 3, R.randrange(256)] if k == 4 else
            [0x04 | r << 3 | R.randrange(2)] if k == 5 else [0xCB, R.randrange(256) & 0xF8 | r] if k == 6 else
            [R.choice([0x27, 0x2F, 0x37, 0x3F, 0x07, 0x0F, 0x17, 0x1F, 0x08])] if k == 7 else R.choice([[0xED, 0x44], [0xED, 0x67], [0xED, 0x6F], [0xDD, 0x24], [0xFD, 0x85]]))
for _ in range(300):
    for x in simple(): rom[pc] = x; pc += 1
SUM(); b('D1 C1 F1 C9')
# D000: C = port B's value for the banks below 8000. The cartridge: Z if its first bytes are this program's. RAM: writes and reads
L('lowbank'); base = pc; b('F3 3E0F D388 79 D38C 79 FEFE 28', r='lbc')
b('0610 2A06C0 CBBC'); L('lb1'); b('7D A8 77 AE 86 82 57 23 7C E67F 67 10', r='lb1'); b('F6FF 18', r='lbe')
L('lbc'); b('210000 7E FEF3 20', r='lbe'); b('23 7E FEC3')   # F3 C3 at 0000
L('lbe'); b('F5 3E0F D388 3EFF D38C F1 FB C9')
assert pc - base <= 0x100 and pc < 0x2000, hex(pc)
for a, n, r in fix:
    if r: assert -128 <= lab[n] - a - 1 < 128, n; rom[a] = (lab[n] - a - 1) & 255
    else: rom[a:a + 2] = lab[n].to_bytes(2, 'little')
def put(n, d): open(os.path.join(O, n), 'wb').write(bytes(d))
rnd = lambda n: bytes(R.randrange(256) for _ in range(n))
put('rom', rom); put('chars', rnd(4096)); put('cart', rom[:0x2000] + rnd(0x6000))
put('mega', b''.join(rom[:0x2000] + rnd(0x2000) for _ in range(8)))
put('tape', b''.join(b'\x55' * 16 + b'\x7f' + rnd(R.randrange(20, 200)) + b'\x55' * R.randrange(17) for _ in range(6)))
put('diska', rnd(172032)); put('diskb', rnd(346112))
