#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up ROM set for mp_lock.sh: random graphics, a small 8088 program and a small 6502 program of our own. No game data.
usage: mp_prog.py OUTDIR MAP SEED   MAP qbert (games 0 to 6) or reactor (7): the board has two address maps
Writes rom.bin (index 0), hs.bin (index 3, the score table's place) and dump.bin (index 4, 4096 saved bytes). Needs GNU as."""
import os
import random
import subprocess
import sys

out, amap, seed = sys.argv[1], sys.argv[2], int(sys.argv[3])
rnd = random.Random(seed)
M = dict(FG=0x3000, BG=0x3800, PAL=0x5000, IO=0x5800) if amap == 'qbert' else dict(FG=0x2000, BG=0x3000, PAL=0x6000, IO=0x7000)
SRC = '''.code16
.arch i8086,nojumps
.intel_syntax noprefix
.set FG,%(FG)d
.set BG,%(BG)d
.set PAL,%(PAL)d
.set IO,%(IO)d
start:
  cli
  cld
  xor ax,ax
  mov ds,ax
  mov es,ax
  mov ss,ax
  mov sp,0x1F00
  mov word ptr [8],offset nmi + 0xE000
  mov word ptr [10],0
  mov byte ptr [0],0x5A
  mov byte ptr [0xFFF],0xA5
  mov bx,%(SEED)d
  mov byte ptr [IO+3],0
  mov di,PAL
  mov cx,32
  call fill
  mov di,FG
  mov cx,256
  call fill
  mov di,BG
  mov cx,1024
  call fill
%(CHR)s
  xor si,si
loop:
  call rand
  mov di,ax
  and di,0xFF
  mov [di+FG],ah          # a sprite's byte moves
  call rand
  mov di,ax
  and di,0x3FF
  mov [di+BG],ah          # a tile changes
  mov al,[di+BG]          # and is read back
  mov [di+0x1000],al
  mov ax,[di+0xC000]      # the program ROMs
  add [0x104],ax
  mov al,[IO]             # DIP switches, inputs
  add al,[IO+1]
  add al,[IO+2]
  add al,[IO+3]
  add al,[IO+4]
  mov [0x102],al
  mov byte ptr [0x1306],bl
  mov byte ptr [0x1307],0
  call rand
  mov [IO+4],al
  inc si
  test si,31
  jnz 1f
  call rand
  mov [IO+2],al           # a sound
  call rand
  and al,0x17             # priority, the flips, the sprite bank
  mov [IO+3],al
1:
  mul bl
  mov [0x106],ax
  jmp loop
fill:
  call rand
  mov [di],ah
  inc di
  loop fill
  ret
rand:                     # 16 bits, quick
  rol bx,1
  add bx,13849
  mov ax,bx
  ret
nmi:
  push ax
  inc byte ptr [0x100]
  mov al,[0x100]
  mov [PAL+3],al
  pop ax
  iret
'''
CHR = '  mov di,0x4000\n  mov cx,512\n  call fill' if amap == 'reactor' else ''
s = out + '/prog.s'
open(s, 'w').write(SRC % dict(M, SEED=seed * 7 + 1, CHR=CHR))
subprocess.run(['as', '--32', '-o', out + '/prog.o', s], check=True)
subprocess.run(['objcopy', '-O', 'binary', '-j', '.text', out + '/prog.o', out + '/prog.bin'], check=True)
prog = bytearray(open(out + '/prog.bin', 'rb').read())
i = prog.index(b'\xc7\x06\x08\x00') + 4
rom = bytearray(rnd.getrandbits(8) for _ in range(0x1D000))
for a in range(0xC000, 0x1C000):          # half of the sprites' dots are clear
    rom[a] &= rnd.getrandbits(8)
rom[0x2000:0x2000 + len(prog)] = prog     # E000 to FFFF
rom[0x3FF0:0x3FF5] = b'\xea\x00\xe0\x00\x00'
# the sound board's 6502: random notes, phonemes at the speech chip's pace, its timer
snd = bytes([0xA2, 0xFF, 0x9A, 0xD8, 0x58,              # LDX #FF TXS CLD CLI
             0xA9, 0xFF, 0x85, 0x10,                    # LDA #FF STA 10
             0xA9, 0xC0, 0x8D, 0x00, 0x30,              # LDA #C0 STA 3000    the speech clock
             0xA9, 0x1B, 0x8D, 0x00, 0x20,              # LDA #1B STA 2000    a first phoneme, "AH"
             # loop at 0x13
             0xAD, 0x00, 0x02, 0x65, 0x10, 0x2A,        # LDA 0200 ADC 10 ROL  the main board's byte
             0x85, 0x10, 0x8D, 0x00, 0x10,              # STA 10 STA 1000      the DAC
             0x8D, 0x14, 0x02, 0xAD, 0x04, 0x02,        # STA 0214 LDA 0204    the RIOT's timer
             0x65, 0x11, 0x85, 0x11, 0xE6, 0x12,        # ADC 11 STA 11 INC 12
             0xD0, 0x16,                                # BNE to the end: the rest every 13 ms or so
             0xA5, 0x11, 0x09, 0x40, 0x8D, 0x00, 0x30,  # LDA 11 ORA #40 STA 3000
             0xE6, 0x14, 0xA5, 0x14, 0x29, 0x01,        # INC 14 LDA 14 AND #1
             0xD0, 0x07,                                # BNE to the end
             0xE6, 0x15, 0xA5, 0x15, 0x8D, 0x00, 0x20,  # INC 15 LDA 15 STA 2000    the next phoneme
             0x4C, 0x13, 0x78])                         # JMP loop
rom[0x1C800:0x1C800 + len(snd)] = snd     # 7800
irq = 0x1C800 + 0x100
rom[irq:irq + 6] = bytes([0xE6, 0x13, 0x40, 0xEA, 0xEA, 0xEA])     # INC 13 RTI
rom[0x1CFFA:0x1D000] = bytes([0x00, 0x79, 0x00, 0x78, 0x00, 0x79])
open(out + '/rom.bin', 'wb').write(rom)
open(out + '/hs.bin', 'wb').write(bytes([0, 0, 8, 0, 0, 64, 0, 8, 0, 2, 0, 1, 0, 16, 4, 0, 0, 0, 0, 0, 0x10, 0, 0x5A, 0xA5]))
d = bytearray(rnd.getrandbits(8) for _ in range(4096))
d[0], d[0xFFF] = 0x5A, 0xA5
d[8:12] = prog[i:i + 2] + b'\0\0'          # the NMI's vector
open(out + '/dump.bin', 'wb').write(d)
print('mp_prog: %s, seed %d, %d bytes of 8088 program' % (amap, seed, len(prog)))
