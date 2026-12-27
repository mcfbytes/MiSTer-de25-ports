#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The test program and the files of tb/de25/coco_lock.sh, all made here (no vendor ROM): a 6809 program that reads and
# writes at random in every range of the machine, drives the PIAs, the SAM, the disk controllers (with HALT and NMI, and
# polled) and the cassette output; a cartridge, a disk ROM, a tape and four disk images of random bytes.
# usage: tb/de25/coco_lock_rom.py SEED OUTDIR
import random, struct, sys
seed, out = int(sys.argv[1]), sys.argv[2]
R = random.Random(seed)
IMM, DIR, IDX, EXT = range(4)
OPS = {'LDA': (0x86, 0x96, 0xA6, 0xB6), 'LDB': (0xC6, 0xD6, 0xE6, 0xF6), 'LDD': (0xCC, 0xDC, 0xEC, 0xFC), 'LDX': (0x8E, 0x9E, 0xAE, 0xBE),
       'LDY': (0x108E, 0x109E, 0x10AE, 0x10BE), 'LDU': (0xCE, 0xDE, 0xEE, 0xFE), 'LDS': (0x10CE,), 'STA': (None, 0x97, 0xA7, 0xB7), 'STB': (None, 0xD7, 0xE7, 0xF7),
       'STD': (None, 0xDD, 0xED, 0xFD), 'STX': (None, 0x9F, 0xAF, 0xBF), 'STU': (None, 0xDF, 0xEF, 0xFF), 'STY': (None, 0x109F, 0x10AF, 0x10BF), 'ANDA': (0x84,), 'ANDB': (0xC4,), 'ORA': (0x8A, 0x9A),
       'ORB': (0xCA, 0xDA), 'EORA': (0x88, 0x98), 'EORB': (0xC8, 0xD8), 'ADDA': (0x8B, 0x9B), 'ADDB': (0xCB, 0xDB), 'ADDD': (0xC3, 0xD3, 0xE3, 0xF3),
       'CMPA': (0x81, 0x91), 'CMPB': (0xC1, 0xD1), 'CMPX': (0x8C,), 'BITA': (0x85, 0x95), 'BITB': (0xC5, 0xD5), 'JSR': (None, 0x9D, 0xAD, 0xBD), 'JMP': (None, 0x0E, 0x6E, 0x7E), 'INC': (None, 0x0C, 0x6C, 0x7C),
       'DEC': (None, 0x0A, 0x6A, 0x7A), 'CLR': (None, 0x0F, 0x6F, 0x7F), 'TST': (None, 0x0D, 0x6D, 0x7D), 'LEAS': (None, None, 0x32), 'LEAX': (None, None, 0x30), 'LEAU': (None, None, 0x33)}
INH = {'MUL': 0x3D, 'RTS': 0x39, 'RTI': 0x3B, 'LSRA': 0x44, 'RORB': 0x56, 'ROLA': 0x49, 'ROLB': 0x59, 'ASLB': 0x58, 'ABX': 0x3A, 'DECB': 0x5A, 'DECA': 0x4A, 'NOP': 0x12, 'INCB': 0x5C, 'CLRA': 0x4F, 'CLRB': 0x5F}
BR = {'BRA': 0x20, 'BHI': 0x22, 'BLS': 0x23, 'BCC': 0x24, 'BHS': 0x24, 'BCS': 0x25, 'BNE': 0x26, 'BEQ': 0x27}
def assemble(src, org, syms):
    for final in (0, 1):
        pc, b = org, bytearray()
        def val(x):
            x = x.strip()
            if '+' in x: p, q = x.split('+'); return val(p) + val(q)
            if x.startswith('$'): return int(x[1:], 16)
            if x.lstrip('-').isdigit(): return int(x)
            if x in syms: return syms[x]
            assert not final, x
            return 0x8000
        def emit(o):
            return bytes([o >> 8, o & 255]) if o > 255 else bytes([o])
        for l in src.split('\n'):
            l = l.split(';')[0].rstrip()
            if not l: continue
            if not l[0].isspace():
                n, _, l = l.partition(':'); syms[n] = pc
                if not l.strip(): continue
            m, _, a = l.strip().partition(' '); a = a.strip()
            if m == 'FCB': c = bytes(val(x) & 255 for x in a.split(','))
            elif m == 'FDB': c = b''.join(struct.pack('>H', val(x)) for x in a.split(','))
            elif m in INH: c = bytes([INH[m]])
            elif m == 'ORCC': c = bytes([0x1A, val(a[1:])])
            elif m == 'ANDCC': c = bytes([0x1C, val(a[1:])])
            elif m in ('PSHS', 'PULS'):
                reg = {'CC': 1, 'A': 2, 'B': 4, 'D': 6, 'X': 16, 'Y': 32, 'U': 64, 'PC': 128}
                c = bytes([0x34 if m == 'PSHS' else 0x35, sum(reg[x] for x in a.split(','))])
            elif m == 'TFR':
                reg = dict(D=0, X=1, Y=2, U=3, S=4, A=8, B=9, CC=10, DP=11); x, y = a.split(','); c = bytes([0x1F, reg[x] << 4 | reg[y]])
            elif m in BR:
                d = val(a) - pc - 2
                assert not final or -128 <= d < 128, (l, d)
                c = bytes([BR[m], d & 255])
            else:
                o = OPS[m]
                wide = m[-1] in 'DXYUS' and m[:2] in ('LD', 'AD', 'CM')
                if a[0] == '#': c = emit(o[IMM]) + (struct.pack('>H', val(a[1:]) & 0xffff) if wide else bytes([val(a[1:]) & 255]))
                elif a[0] == '<': c = emit(o[DIR]) + bytes([val(a[1:])])
                elif ',' in a:
                    off, r = [x.strip() for x in a.replace('[', '').replace(']', '').split(',')]
                    ind = 0x10 if a[0] == '[' else 0
                    post = r.count('+'); rr = {'X': 0, 'Y': 0x20, 'U': 0x40, 'S': 0x60}[r.strip('+')]
                    if post: c = emit(o[IDX]) + bytes([0x80 | rr | ind | (post - 1)])
                    elif off == 'B': c = emit(o[IDX]) + bytes([0x85 | rr | ind])
                    elif off == '': c = emit(o[IDX]) + bytes([0x84 | rr | ind])
                    else: c = emit(o[IDX]) + bytes([0x88 | rr | ind, val(off) & 255])
                else: c = emit(o[EXT]) + struct.pack('>H', val(a) & 0xffff)
            b += c; pc += len(c)
    return bytes(b)

RAMCODE = 0x0500
ramcode = '''
 STA $FFDF
 STB ,X
 LDA ,X
 STA ,U
 LDD ,U
 LDD ,X++
 LDB ,X
 STA $FFDE
 RTS
'''
PROG = '''
RESET: ORCC #$50
 LDS #$07F0
 CLRA
 TFR A,DP
 LDD #SEED
 STD <$10
 CLR <$12
 CLR <$13
 CLR <$14
 CLR <$20
 LDA #$A5
 STA <$21
 LDX #RAMSRC
 LDU #$0500
CPY: LDA ,X+
 STA ,U+
 CMPX #RAMEND
 BNE CPY
 LDA #$30
 STA $FF01
 STA $FF03
 STA $FF21
 STA $FF23
 CLR $FF00
 LDA #$FF
 STA $FF02
 LDA #$FE
 STA $FF20
 LDA #$FE
 STA $FF22
 LDA #$34
 STA $FF01
 LDA #$35
 STA $FF03
 LDA #$34
 STA $FF21
 LDA #$3C
 STA $FF23
 CLR $FF22
 LDX #$FF48
 LDY #$FF40
 LDA MACH
 BEQ ISCOCO
 LDX #$FF40
 LDY #$FF48
ISCOCO: STX <$22
 STY <$24
 ANDCC #$EF
MAIN: JSR RND
 ANDB #$3F
 ASLB
 LDX #TABLE
 ABX
 JSR [,X]
 INC <$16
 BRA MAIN

RND: LDD <$10
 LSRA
 RORB
 BCC RND1
 EORA #$B4
RND1: STD <$10
 PSHS D
 MUL
 ADDD ,S++
 EORB <$16
 RTS
SUM: ADDD <$12
 ROLB
 ROLA
 STD <$12
OPNOP: RTS
RADDR: JSR RND
 ANDA #$7F
 CMPA #$08
 BHS RA1
 ADDA #$08
RA1: TFR D,X
 RTS

OPW: JSR RADDR
 JSR RND
 STB ,X
 STA ,X
 RTS
OPWD: JSR RADDR
 JSR RND
 STD ,X
 RTS
OPR: JSR RADDR
 LDD ,X
 JMP SUM
OPROM: JSR RND
 ANDA #$3F
 ADDA #$80
 TFR D,X
 LDD ,X
 JMP SUM
OPCART: JSR RND
 ORA #$C0
 CMPA #$FF
 BEQ OPNOP
 TFR D,X
 LDD ,X
 JMP SUM
OPWROM: JSR RND
 ORA #$80
 CMPA #$FF
 BEQ OPNOP
 TFR D,X
 JSR RND
 STB ,X
 LDA ,X
 JMP SUM
OPFILL: JSR RADDR
 CMPA #$7F
 BEQ OPNOP
 LDA #$20
 STA <$17
OPF1: JSR RND
 STD ,X++
 DEC <$17
 BNE OPF1
 RTS
OPIO: JSR RND
 ANDB #$07
 LDX #$FF00
 ABX
 LDA ,X
 JSR SUM
 LDB <$11
 ANDB #$03
 LDX #$FF20
 ABX
 LDA ,X
 JMP SUM
OPVDG: JSR RND
 ANDB #$FE
 STB $FF22
 RTS
OPSAM: JSR RND
 ANDB #$1F
 CMPB #$13
 BHI OPRET
 LDX #$FFC0
 ABX
 STA ,X
OPRET: RTS
OPSPD: JSR RND
 ANDB #$03
 LDX #$FFD6
 ABX
 STA ,X
 RTS
OPALL: PSHS CC
 ORCC #$50
 JSR RND
 ORA #$80
 CMPA #$FE
 BHS OPALLX
 TFR D,X
 JSR RND
 ORA #$80
 CMPA #$FE
 BHS OPALLX
 TFR D,U
 JSR $0500
 JSR SUM
OPALLX: PULS CC,PC
OPKB: JSR RND
 STB $FF02
 NOP
 LDA $FF00
 STA <$18
 JMP SUM
OPDAC: JSR RND
 STB $FF20
 LDA $FF00
 STA <$19
 LDA $FF20
 JMP SUM
OPCR: JSR RND
 ANDB #$08
 ORB #$34
 STB $FF01
 ANDA #$08
 ORA #$35
 STA $FF03
 LDB <$10
 ANDB #$08
 ORB #$34
 BITA #$08
 BEQ OPCR1
 INCB
OPCR1: STB $FF23
 RTS
OPMOT: JSR RND
 ANDB #$0B
 CMPB #$08
 BHS OPMO1
 LDA #$3C
 STA $FF21
 RTS
OPMO1: LDA #$34
 STA $FF21
 RTS
OPDEL: JSR RND
 ANDA #$03
 TFR D,X
OPDE1: LEAX -1,X
 BNE OPDE1
 RTS

IRQ: LDA $FF02
 INC <$1A
 RTI
FIRQ: PSHS A
 LDA $FF22
 INC <$1B
 PULS A
 RTI
NMI: LDA <$21
 CMPA #$A5
 BEQ NMI0
 JMP RESET          ; upstream's CPU takes an NMI after power-up, before LDS
NMI0: TST <$20
 BNE NMI1
 INC <$1C
 RTI
NMI1: CLR <$20
 LDA $FF48
 LEAS 12,S
 JMP DEND

; ---- disks. $22: the controller's address, $24: the control register, $26: the control value, $20: NMI ends a transfer
DBITS: FCB 1,2,4,$40
DSEL: JSR RND
 ANDB #$03
 LDX #DBITS
 TST MACH
 BNE DSEL2
 LDB B,X
 ORB #$28
 CMPB #$60
 BHS DSEL3
 BITA #$01
 BEQ DSEL3
 ORB #$40
 BRA DSEL3
DSEL2: ORB #$04
DSEL3: STB <$26
 LDX <$24
 STB ,X
 LDY <$22
 RTS
; waits for the end of a command, with a limit; then forces it
DWAIT: LDU #$0800
DWA1: LDA ,Y
 BITA #$01
 BEQ DWA2
 LEAU -1,U
 STU <$2A
 BNE DWA1
 LDA #$D0
 STA ,Y
 JSR OPDEL
DWA2: LDA ,Y
 JMP SUM
DSEEK: JSR RND
 ANDB #$1F
 STB 3,Y
 LDA #$17
 STA ,Y
 JSR DDLY
 JSR DWAIT
 JSR RND
 ANDB #$0F
 INCB
 STB 2,Y
 RTS
DDLY: LDB #$0A
DDL1: DECB
 BNE DDL1
 RTS
OPSEEK: PSHS CC
 ORCC #$50
 JSR DSEL
 JSR DWAIT
 JSR DSEEK
 LDA 1,Y
 LDB 2,Y
 JSR SUM
 PULS CC,PC
; read and write as Disk BASIC does: HALT paces the CPU, NMI ends the loop
OPDHR: TST MACH
 BNE OPDPR
 PSHS CC
 ORCC #$50
 JSR DSEL
 JSR DWAIT
 JSR DSEEK
 LDX #$0900
 LDA #1
 STA <$20
 LDA #$88
 STA ,Y
 JSR DDLY
 LDA <$26
 ORA #$80
 STA $FF40
DHR1: LDA $FF4B
 STA ,X+
 BRA DHR1
DEND: STX <$28
 LDA <$26
 STA $FF40
 LDA $FF40
 JSR SUM
 INC <$1D
 PULS CC,PC
OPDHW: TST MACH
 BNE OPDPW
 PSHS CC
 ORCC #$50
 JSR DSEL
 JSR DWAIT
 JSR DSEEK
 JSR RADDR
 LDA #1
 STA <$20
 LDA #$A8
 STA ,Y
 JSR DDLY
 LDA <$26
 ORA #$80
 STA $FF40
DHW1: LDA ,X+
 STA $FF4B
 BRA DHW1
; polled, with the NMI off
OPDPR: PSHS CC
 ORCC #$50
 JSR DSEL
 ANDB #$DF
 STB ,X
 STB <$26
 JSR DWAIT
 JSR DSEEK
 LDA #$88
 LDB <$10
 ANDB #$02
 STB <$2C
 ORA <$2C
 STA ,Y
 JSR DDLY
 LDX #$0A00
 LDU #$8000
DPR1: LDA ,Y
 BITA #$02
 BNE DPR2
 BITA #$01
 BEQ DPR3
 LEAU -1,U
 STU <$2A
 BNE DPR1
 BRA DPR3
DPR2: LDA 3,Y
 STA ,X+
 BRA DPR1
DPR3: INC <$1E
 JSR DWAIT
 PULS CC,PC
OPDPW: PSHS CC
 ORCC #$50
 JSR DSEL
 ANDB #$DF
 STB ,X
 STB <$26
 JSR DWAIT
 JSR DSEEK
 JSR RADDR
 LDA #$A8
 STA ,Y
 JSR DDLY
 LDU #$8000
DPW1: LDA ,Y
 BITA #$02
 BNE DPW2
 BITA #$01
 BEQ DPR3
 LEAU -1,U
 STU <$2A
 BNE DPW1
 BRA DPR3
DPW2: LDA ,X+
 STA 3,Y
 BRA DPW1
OPDADR: PSHS CC
 ORCC #$50
 JSR DSEL
 ANDB #$DF
 STB ,X
 STB <$26
 JSR DWAIT
 LDA #$C0
 STA ,Y
 JSR DDLY
 LDX #$0B00
 LDU #$8000
 BRA DPR1
; a read cut short by a Force Interrupt while its block is asked for, then a read of another sector at once
OPDFI: PSHS CC
 ORCC #$50
 JSR DSEL
 ANDB #$DF
 STB ,X
 STB <$26
 JSR DWAIT
 JSR DSEEK
 LDA #$88
 STA ,Y
 LDB #$80           ; a Dragon's controller asks for its block 40,000 clocks after the command, a CoCo's 7,000
 TST MACH
 BEQ DFI0
 JSR CDEL
DFI0: LDB <$11
 ANDB #$1F
 ADDB #$10
 JSR CDEL
 LDA #$D0
 STA ,Y
 JSR DDLY
 INC 2,Y
 LDA <$16
 ANDA #$20
 ORA #$88
 STA ,Y
 JSR DDLY
 LDA 1,Y
 LDB 2,Y
 JSR SUM
 LDX <$24
 LDA ,X
 JSR SUM
 LDX #$0A00
 LDU #$8000
 LDA <$16
 ANDA #$20
 BEQ DFI1
 JMP DPW1
DFI1: JMP DPR1

; ---- a cassette block through the DAC, high half first (the receiver times rise to rise, up to 63 samples): leader, sync, type, length, data, sum. $30 the byte, $31 bits, $32 bytes
CBYTE: STA <$30
 LDA #8
 STA <$31
CBY1: LDA <$30
 LSRA
 STA <$30
 BCS CONE
 LDA #$FC
 STA $FF20
 LDB #9
 JSR CDEL
 CLR $FF20
 LDB #6
 JSR CDEL
 BRA CBY2
CONE: LDA #$FC
 STA $FF20
 LDB #1
 JSR CDEL
 CLR $FF20
CBY2: DEC <$31
 BNE CBY1
 RTS
CDEL: DECB
 BNE CDEL
 RTS
OPCASW: PSHS CC
 ORCC #$50
 STA $FFD6
 STA $FFD8
 LDA #$3C
 STA $FF21
 LDA #3
 STA <$32
OCW1: LDA #$55
 JSR CBYTE
 DEC <$32
 BNE OCW1
 LDA #$3C
 JSR CBYTE
 LDB <$1F           ; the types in turn
 ANDB #$03
 LDX #CTYPE
 LDA B,X
 JSR CBYTE
 LDB <$11
 ANDB #$0F
 STB <$32
 TFR B,A
 JSR CBYTE
OCW2: TST <$32
 BEQ OCW3
 LDA <$11
 ADDA <$32
 JSR CBYTE
 DEC <$32
 BRA OCW2
OCW3: LDA <$11
 JSR CBYTE
 LDA #$55
 JSR CBYTE
 INC <$1F
 PULS CC,PC
CTYPE: FCB 0,0,1,$FF
TABLE: FDB OPW,OPWD,OPR,OPROM,OPCART,OPWROM,OPFILL,OPFILL,OPIO,OPVDG,OPSAM,OPSPD,OPALL,OPKB,OPDAC,OPCR
 FDB OPW,OPWD,OPR,OPROM,OPCART,OPWROM,OPFILL,OPFILL,OPIO,OPDAC,OPSAM,OPSAM,OPALL,OPKB,OPDAC,OPMOT
 FDB OPW,OPWD,OPR,OPROM,OPCART,OPWROM,OPFILL,OPFILL,OPIO,OPKB,OPSAM,OPCASW,OPALL,OPKB,OPSEEK,OPDHR
 FDB OPW,OPDHW,OPR,OPDPR,OPDFI,OPDPW,OPDADR,OPFILL,OPIO,OPVDG,OPDFI,OPCASW,OPALL,OPCASW,OPDHR,OPDHW
'''
def image(mach):
    syms = {'SEED': (seed * 7919 + mach * 257 + 1) & 0xffff | 1}
    code = assemble(ramcode, RAMCODE, {})
    syms['MACH'], syms['RAMSRC'], syms['RAMEND'] = 0xBE00, 0xBE10, 0xBE10 + len(code)
    p = assemble(PROG, 0x8000, syms)
    rom = bytearray(R.randrange(256) for _ in range(0x4000))
    assert len(p) < 0x3000
    rom[:len(p)] = p
    rom[0x3E00] = mach
    rom[0x3E10:0x3E10 + len(code)] = code
    for a, n in ((0xBFF2, 'IRQ'), (0xBFF4, 'IRQ'), (0xBFF6, 'FIRQ'), (0xBFF8, 'IRQ'), (0xBFFA, 'IRQ'), (0xBFFC, 'NMI'), (0xBFFE, 'RESET')):
        rom[a - 0x8000:a - 0x8000 + 2] = struct.pack('>H', syms[n])
    return rom
rnd = lambda n: bytes(R.randrange(256) for _ in range(n))
open(out + '/boot0', 'wb').write(image(0))
open(out + '/boot1', 'wb').write(image(1))
a = image(2); b = bytearray(a)
for i in range(0x3000, 0x3E00): b[i] = R.randrange(256)       # the second bank: the same program, other data
open(out + '/boot2', 'wb').write(a + b)
open(out + '/boot3', 'wb').write(rnd(24576))
open(out + '/cart', 'wb').write(rnd(16384))
# a tape: leader, blocks with their syncs, an end block
t = b'\x55' * 6
for k in range(12): d = rnd(R.randrange(1, 9)); t += b'\x55\x3c\x01' + bytes([len(d)]) + d + bytes([sum(d) + 1 + len(d) & 255]) + b'\x55'
open(out + '/tape', 'wb').write((b'\x55' * 4 + b'\x3c\x00\x01A\x42\x55\x55\x55' + t + b'\x55\x3c\xff\x00\xff\x55' + rnd(4096)))
# four disks: an EDSK image of 256-byte sectors (drive 0 reads those), and raw ones, the last two-sided
sec, trks = 18, 12
hdr = b'EXTENDED CPC DSK File\r\nDisk-Info\r\n'.ljust(48, b'\0') + bytes([trks, 1, 0, 0]) + bytes([1 + sec]) * trks
e = hdr.ljust(256, b'\0')
for trk in range(trks):
    h = b'Track-Info\r\n\0\0\0\0' + bytes([trk, 0, 0, 0, 1, sec, 0x20, 0xE5])
    for s in range(sec): h += bytes([trk, 0, s + 1, 1, 0, 0, 0, 1])
    e += h.ljust(256, b'\0') + rnd(256 * sec)
open(out + '/disk0', 'wb').write(e)
open(out + '/disk1', 'wb').write(rnd(161280))
open(out + '/disk2', 'wb').write(rnd(184320))
open(out + '/disk3', 'wb').write(rnd(368640))
