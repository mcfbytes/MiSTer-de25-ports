# SPDX-License-Identifier: GPL-3.0-or-later
"""The download file of the emu bench (irem_emu_tb.sv), as Main sends an M72 board's (rtl/rom.sv): the board byte, then regions. A V30
program (tiles, palettes, sprites, both interrupts, sound latches, a checksum of its own ROM in a loop) and a Z80 program that the V30
copies to the sound RAM (YM2151 with a timer interrupt, latch by interrupt, latch by NMI).
usage: irem_prog.py OUTDIR   needs GNU as and objcopy for i386"""
import random, subprocess, sys
O = sys.argv[1]
random.seed(1987)
ASM = r'''
.code16
.intel_syntax noprefix
.org 0
.rept 32
.word dflt, 0
.endr
.word vblank, 0
.word dflt, 0
.word raster, 0
.rept 221
.word dflt, 0
.endr
.org 0x400
start: cli
 mov ax, 0x4000
 mov ss, ax
 mov sp, 0x8000
 xor ax, ax
 mov ds, ax
 out 2, al                       # the Z80 off the bus: its RAM is ours
 cld
 mov ax, 0xE000
 mov es, ax
 mov si, offset z80
 xor di, di
 mov cx, 0x400
 rep movsw
 mov al, 0x10
 out 2, al                       # the Z80 runs
 mov ax, 0xC800
 mov bx, 0x0421
 call pal
 mov ax, 0xCC00
 mov bx, 0x0A57
 call pal
 mov ax, 0xD000
 mov bx, 0x1235
 call tiles
 mov ax, 0xD800
 mov bx, 0x0B71
 call tiles
 mov ax, 0xC000
 mov es, ax
 mov si, offset sprites
 xor di, di
 mov cx, 0x200
 rep movsw
 mov ax, 0x4000
 mov es, ax
 xor di, di
 xor ax, ax
 mov cx, 0x100
 rep stosw
 mov al, 0x13                    # the interrupt controller: edges, single, vectors 20h.., ends by itself
 out 0x40, al
 mov al, 0x20
 out 0x42, al
 mov al, 0x0F
 out 0x42, al
 mov al, 0xFA
 out 0x42, al
 mov ax, 0x0100
 out 6, ax
 call sum
 mov es:[0x12], dx               # the ROM's sum, once
 sti
main: call sum
 cmp dx, es:[0x12]
 je 1f
 inc word ptr es:[0x10]          # a word of the ROM came back wrong
1: mov ax, dx
 mov bx, es:[0]
 mul bx
 mov cx, 0x0155
 xor dx, dx
 div cx
 mov es:[0x14], ax
 mov ax, 0xD000                  # a tile word written, read back
 mov ds, ax
 mov bx, es:[0x16]
 add bx, 0x26
 and bx, 0x3FFE
 mov es:[0x16], bx
 mov ax, bx
 xor ax, 0x05A5
 mov [bx], ax
 cmp ax, [bx]
 je 2f
 inc word ptr es:[0x10]
2: xor ax, ax
 mov ds, ax
 inc word ptr es:[0x18]
 jmp main
sum: mov si, 0x1000
 mov cx, 0x300
 xor dx, dx
3: lodsw
 add dx, ax
 rol dx, 1
 loop 3b
 ret
pal: mov es, ax
 mov di, 0
 mov dx, 3
4: mov cx, 0x100
 mov ax, bx
5: stosw
 add ax, bx
 loop 5b
 add di, 0x200
 add bx, 0x1003
 dec dx
 jnz 4b
 ret
tiles: mov es, ax
 xor di, di
 mov ax, bx
 mov cx, 0x2000
6: stosw
 add ax, bx
 loop 6b
 ret
vblank: push ax
 push bx
 push es
 mov ax, 0x4000
 mov es, ax
 inc word ptr es:[0]
 mov ax, es:[0]
 out 0x82, ax                    # both layers' scroll
 neg ax
 out 0x86, ax
 shl ax, 1
 out 0x80, ax
 out 4, al                       # sprite DMA
 in ax, 0
 mov es:[0x20], ax
 in ax, 4
 mov es:[0x22], ax
 mov ax, 0xC000                  # a sprite moves
 mov bx, es:[0]
 and bx, 0x3F
 shl bx, 3
 mov es, ax
 inc word ptr es:[bx+6]
 mov ax, 0x4000
 mov es, ax
 mov ax, es:[0]
 test al, 3
 jnz 7f
 out 0, al                       # a sound latch
7: test al, 7
 jnz 8f
 out 0xC0, al                    # the other one, by NMI
8: pop es
 pop bx
 pop ax
 iret
raster: push ax
 push es
 mov ax, 0x4000
 mov es, ax
 inc word ptr es:[2]
 mov ax, es:[2]
 shl ax, 2
 out 0x82, ax
 pop es
 pop ax
 iret
dflt: iret
.org 0x1000
z80: .incbin "z80.bin"
.org 0x1800
sprites: .incbin "spr.bin"
.org 0x2000
'''
z = bytearray(0x800)
def put(a, *b):
    for x in b: z[a] = x & 255; a += 1
    return a
L = [(0x14, 0x30), (0x10, 0xC0), (0x11, 0), (0x08, 0), (0x18, 0xC0), (0x19, 0x7F), (0x19, 0x90), (0x1B, 2)]
for c in range(8):
    L += [(0x20 + c, 0xC7), (0x28 + c, 0x3A + 5 * c), (0x30 + c, 0), (0x38 + c, 0x21)]
    for o in range(4): L += [(0x40 + c + 8 * o, 1 + o), (0x60 + c + 8 * o, 0x10 + 4 * o), (0x80 + c + 8 * o, 0x1F), (0xA0 + c + 8 * o, 5), (0xC0 + c + 8 * o, 2), (0xE0 + c + 8 * o, 0x26)]
L += [(8, 0x78 + c) for c in range(8)] + [(0x14, 0x15)]
T = 0x200
a = T
for q in L: a = put(a, *q)
put(a, 2)                                                    # register 2 does not exist: the end
W = lambda: [0xDB, 1, 0x07, 0x38, 0xFB]                      # IN A,(1); RLCA; JR C,-5: the YM is busy
a = put(0, 0x18, 0x7E)                                       # JR 80h
a = put(0x80, 0xF3, 0x31, 0x00, 0xF0, 0xED, 0x46, 0x21, T & 255, T >> 8)
lp = a
a = put(a, *W(), 0x7E, 0xFE, 0x02, 0x28, 0x0F, 0xD3, 0, 0x23, 0xE5, 0xE1, *W()[:0], 0xDB, 1, 0x07, 0x38, 0xFB, 0x7E, 0xD3, 1, 0x23)
j = lp + 8; z[j + 1] = a + 2 - (j + 2)
a = put(a, 0x18, lp - a - 2)
a = put(a, 0xFB, 0x21, 0x00, 0x80, 0x0E, 0x00)
lp = a
a = put(a, 0x79, 0x86, 0x77, 0x23, 0xCB, 0xBC, 0xCB, 0xFC, 0x0C, 0x3A, 0x02, 0xF1, 0x81, 0x32, 0x04, 0xF1)   # a sum over 8000..FFFF
a = put(a, 0xCB, 0xB4, 0xCB, 0xAC, 0x18, lp - a - 6)         # RES 6,H; RES 5,H: 8000..9FFF
for v in (0x08, 0x18, 0x28, 0x38): put(v, 0xC3, 0x00, 0x01)  # RST 08, 18, 28: JP 100
a = put(0x100, 0xF5, 0xC5, 0xDB, 1, 0x47, 0xE6, 1, 0x28, 0x15)
i = a
a = put(a, *W(), 0x3E, 0x14, 0xD3, 0, *W(), 0x3E, 0x15, 0xD3, 1, 0x3A, 0x00, 0xF1, 0x3C, 0x32, 0x00, 0xF1)
z[i - 1] = a - i
a = put(a, 0xDB, 2, 0x32, 0x02, 0xF1, 0xD3, 6, *W(), 0x3E, 0x28, 0xD3, 0, *W(), 0x3A, 0x02, 0xF1, 0xE6, 0x7F, 0xD3, 1)
a = put(a, 0xC1, 0xF1, 0xFB, 0xC9)
assert a < 0x200
put(0x66, 0xF5, 0xDB, 4, 0x32, 0x03, 0xF1, 0xF1, 0xED, 0x45)
open(O + '/z80.bin', 'wb').write(z)
s = bytearray()
for n in range(128):
    y, x = 0x20 + n * 11 % 0x130, 0x40 + 0x100 * (n & 1) + n * 37 % 0x180
    # a last sprite two wide makes the engine step over the table's end: it reads on until the line ends (own: not so)
    width = 0 if n == 127 and len(sys.argv) > 2 else n % 2
    for w in (y, random.randrange(65536), n & 15 | (n * 7 & 3) << 10 | (n % 3) << 12 | width << 14, x): s += bytes((w & 255, w >> 8))
open(O + '/spr.bin', 'wb').write(s)
open(O + '/prog.s', 'w').write(ASM)
subprocess.run(['as', '--32', '-o', 'prog.o', 'prog.s'], cwd=O, check=True)
subprocess.run(['objcopy', '-O', 'binary', '-j', '.text', 'prog.o', 'prog.bin'], cwd=O, check=True)
p = open(O + '/prog.bin', 'rb').read()
assert len(p) == 0x2000 and p[0x80:0x82] != p[0:2]
f = bytearray([0])                                            # M72, memory map 0, no MCU
def region(r, d): f.extend([r, len(d) >> 16, len(d) >> 8 & 255, len(d) & 255]); f.extend(d)
region(0, p)
for r in (1, 2, 3): region(r, bytes(random.randrange(256) for _ in range(512)))
open(O + '/rom.hex', 'w').write(''.join('%02x\n' % b for b in f))
print(len(f))
