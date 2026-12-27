#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""usage: scv_prog.py SEED CARTLEN OUTDIR [code]

The made-up boot.rom and cartridge for tb/de25/scv_lockstep.sh, as hex text (no game or console data). Random bytes, but
for a short uPD7801 program at 0x100: it copies the cartridge over video RAM, the background and sprite memories, sets the
video registers, starts the sound chip, goes through the cartridge RAM and the CPU's RAM, then runs into random code.
With `code` it only starts the sound chip and the interrupts and runs into code at once, the code being
legal opcodes only (the table is uc-ird.svh), wherever a jump enters it, as an illegal one stops the CPU for good.
The sound chip's program is random too, with many OUT DA instructions, or it would stay silent."""
import os, random, re, sys
seed, cartlen, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
r = random.Random(seed)
rom = [r.randrange(256) for _ in range(6144)]
cart = [r.randrange(256) for _ in range(cartlen)]
code = sys.argv[4:] == ['code']
if code:
    op = {int(x, 16): u for x, u in re.findall(r"ird_lut\['h(\w+)\] = \{UA_(\w+)", open('rtl/scv/upd7800/uc-ird.svh').read())}
    PREFIX = {0x48: 1, 0x4C: 2, 0x4D: 3, 0x60: 4, 0x64: 5, 0x70: 6, 0x74: 7}
    second = {p: [b for b in range(256) if (PREFIX[p] << 8 | b) in op and (b in op or b in PREFIX)] for p in PREFIX}
    jump = [b for b in range(256) if re.match('(JR|JRE_.|JMP|JB|CAL.|RET.?|INT)$', op.get(b, ''))]
    plain = [b for b in range(256) if b in op and b not in jump]
    def stream(n):                                  # one jump in 30, or the CPU would never run far
        s = [0]
        while len(s) < n:
            k = r.randrange(30)
            s.append(r.choice(second[s[-1]]) if s[-1] in PREFIX else r.choice(jump) if k == 0 else
                     r.choice(sorted(PREFIX)) if k < 18 else r.choice(plain))
        return s[:n]
    rom[0:4096] = stream(4096)
    rom[0x80:0x100] = [r.choice(plain) if i % 2 == 0 else r.randrange(0x0A, 0x10) for i in range(128)]  # CALT's table
    rom[0xFF0:0x1000] = [0, 0, 0, 0x54, 0x00, 0x0A] + [0x54, 0x00, 0x0A] * 3 + [0]     # back to 0A00 at the end
    cart = stream(cartlen)
for i in range(512):                                # the sound chip's words, low byte first
    k = r.randrange(10)
    w = (0x0502 if k < 2 else 0x3400 | r.randrange(256) if k < 4 else 0x8000 | r.randrange(256) if k < 5 else
         0x6000 | r.randrange(512) if k < 6 and i % 8 == 0 else r.randrange(65536))
    rom[5120 + 2 * i:5122 + 2 * i] = [w & 255, w >> 8]
rom[0:3] = [0x54, 0x00, 0x01]                       # JMP 0100
p = []
def lxi(op, v): p.extend([op, v & 255, v >> 8])     # 04 SP, 14 BC, 24 DE, 34 HL
def mvi(reg, v): p.extend([0x68 + 'VABCDEHL'.index(reg), v])
def copy(pages):                                    # (DE+) <- (HL+), `pages` times 256 bytes
    mvi('B', pages - 1)
    mvi('C', 0xFF); p.extend([0x31, 0x52, 0xFB])    # L: MVI C,FF / BLOCK / DCR B (skips on borrow) / JR L
def port_c(v): mvi('A', v); p.extend([0x4D, 0xC2])  # MOV PC,A: bit 3 runs the sound chip, 5 and 6 go to the cartridge
def store(v): mvi('A', v); p.append(0x3D)           # STAX (HL+)
lxi(0x04, 0xFFD2)
mvi('V', 0xFF)
port_c(0x08)
full = len(p)
lxi(0x34, 0x8000); lxi(0x24, 0x2000); copy(20)      # video RAM, background, sprites: 2000-33FF
lxi(0x34, 0x3400)
for v in (r.randrange(256) & 0xE2 | 0x11, r.randrange(256), r.randrange(256), r.randrange(256)): store(v)
port_c(0x68)
lxi(0x34, 0x9000); lxi(0x24, 0xE000); copy(1)       # cartridge RAM (4K or 8K mapper)
lxi(0x34, 0xA000); lxi(0x24, 0xF000); copy(1)
lxi(0x34, 0xF000); lxi(0x24, 0xFF80); mvi('C', 0x4F); p.append(0x31)     # cartridge RAM to the CPU's RAM, below the stack
lxi(0x34, 0xFF80); lxi(0x24, 0x2100); mvi('C', 0x4F); p.append(0x31)     # and that to video RAM
lxi(0x34, 0x3600)
for _ in range(8): store(r.randrange(256))          # the sound chip's port
if code: del p[full:]
p.extend([0x48, 0x20])                              # EI
rom[0x100:0x100 + len(p)] = p
for name, img in (('boot', rom), ('cart', cart)):
    with open(os.path.join(out, '%s%d.hex' % (name, seed)), 'w') as f:
        f.write(''.join('%02x\n' % b for b in img))
