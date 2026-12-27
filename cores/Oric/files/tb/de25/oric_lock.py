#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Inputs of oric_lock.sh in OUT: rom.hex, a 16 KB test program of our own (no ROM of the Oric is used) for ROM arrangement ARM; disk.hex, a
# small extended DSK image; tape.hex, a TAP file of four segments. With `text`: both cores' Verilog, for one bench.
# usage: tb/de25/oric_lock.py OUT ARM        ARM: atmos, oric1, pravetz, ultra, bios
#        tb/de25/oric_lock.py OUT text UPSTREAM     (OUT/up.v, OUT/a5.v: GHDL's netlists, which this edits)
import random, re, sys
OUT = sys.argv[1]
R = random.Random(20261224)
IMP = dict(BRK=0, PHP=8, CLC=0x18, PLP=0x28, SEC=0x38, RTI=0x40, PHA=0x48, CLI=0x58, RTS=0x60, PLA=0x68, SEI=0x78, DEY=0x88, TXA=0x8A, TYA=0x98,
           TXS=0x9A, TAY=0xA8, TAX=0xAA, CLV=0xB8, TSX=0xBA, INY=0xC8, DEX=0xCA, CLD=0xD8, INX=0xE8, NOP=0xEA, ASL=0x0A, ROL=0x2A, LSR=0x4A, ROR=0x6A)
BR = dict(BPL=0x10, BMI=0x30, BVC=0x50, BVS=0x70, BCC=0x90, BCS=0xB0, BNE=0xD0, BEQ=0xF0)
G1 = dict(ORA=0, AND=0x20, EOR=0x40, ADC=0x60, STA=0x80, LDA=0xA0, CMP=0xC0, SBC=0xE0)
M1 = {'(z,x)': 1, 'z': 5, '#': 9, 'a': 0x0D, '(z),y': 0x11, 'z,x': 0x15, 'a,y': 0x19, 'a,x': 0x1D}
G2 = {('ASL', 'z'): 6, ('ASL', 'a'): 0xE, ('ROL', 'z'): 0x26, ('ROL', 'a'): 0x2E, ('LSR', 'z'): 0x46, ('LSR', 'a'): 0x4E, ('ROR', 'z'): 0x66, ('ROR', 'a'): 0x6E,
      ('INC', 'z'): 0xE6, ('INC', 'a'): 0xEE, ('INC', 'a,x'): 0xFE, ('DEC', 'z'): 0xC6, ('DEC', 'a'): 0xCE, ('DEC', 'a,x'): 0xDE, ('STX', 'z'): 0x86, ('STX', 'a'): 0x8E,
      ('STY', 'z'): 0x84, ('STY', 'a'): 0x8C, ('LDX', '#'): 0xA2, ('LDX', 'z'): 0xA6, ('LDX', 'a'): 0xAE, ('LDX', 'a,y'): 0xBE, ('LDY', '#'): 0xA0, ('LDY', 'z'): 0xA4,
      ('LDY', 'a'): 0xAC, ('LDY', 'a,x'): 0xBC, ('CPX', '#'): 0xE0, ('CPY', '#'): 0xC0, ('BIT', 'z'): 0x24, ('BIT', 'a'): 0x2C, ('JMP', 'a'): 0x4C, ('JMP', '(a)'): 0x6C, ('JSR', 'a'): 0x20}

def asm(src, org, sym):
    """Two passes over 'label: OP operand' lines; !b bytes, !fill n; numbers $hex or decimal, <x >x and x+n."""
    def val(e, final):
        e = e.strip()
        if e[0] in '<>': v = val(e[1:], final); return (v & 255) if e[0] == '<' else v >> 8
        m = re.fullmatch(r'(.+)([+-])(\w+)', e)
        if m: v, w = val(m[1], final), val(m[3], final); return v + w if m[2] == '+' else v - w
        if e[0] == '$': return int(e[1:], 16)
        if e[0].isdigit(): return int(e)
        if e in sym: return sym[e]
        if final: sys.exit('oric_lock: no symbol ' + e)
        return 0x1234
    for final in (False, True):
        pc, out = org, bytearray()
        for line in src.split('\n'):
            line = line.split(';')[0].strip()
            while re.match(r'\w+:', line):
                n, line = line.split(':', 1); line = line.strip(); sym[n] = pc
            if not line: continue
            op, _, a = line.partition(' '); a = a.strip().replace(' ', '')
            if op == '!b': b = bytes(val(x, final) & 255 for x in a.split(','))
            elif op == '!fill': b = bytes(R.randrange(256) if final else 0 for _ in range(int(a)))
            elif op in BR:
                d = val(a, final) - pc - 2
                if final and not -128 <= d <= 127: sys.exit('oric_lock: branch too far: ' + line)
                b = bytes((BR[op], d & 255))
            elif not a: b = bytes((IMP[op],))
            else:
                if a[0] == '#': m, e = '#', a[1:]
                elif a.endswith('),Y'): m, e = '(z),y', a[1:-3]
                elif a.endswith(',X)'): m, e = '(z,x)', a[1:-3]
                elif a[0] == '(': m, e = '(a)', a[1:-1]
                else:
                    ix = a[-2:].lower() if a[-2:] in (',X', ',Y') else ''
                    e = a[:-2] if ix else a
                    m = ('z' if re.fullmatch(r'\$[0-9A-F]{2}', e) and op not in ('JMP', 'JSR') and (op, 'z' + ix) in G2 or op in G1 and re.fullmatch(r'\$[0-9A-F]{2}', e) and ix != ',y' else 'a') + ix
                c = G1[op] + M1[m] if op in G1 and m in M1 else G2.get((op, m))
                if c is None: sys.exit('oric_lock: no form ' + line)
                v = val(e, final); b = bytes((c, v & 255)) if m in ('#', 'z', 'z,x', '(z,x)', '(z),y') else bytes((c, v & 255, v >> 8 & 255))
            out += b; pc += len(b)
    return bytes(out)

PROG = """
reset: SEI
 CLD
 LDX #$FF
 TXS
 LDA #$FF
 STA $0303
 LDA #$F7
 STA $0302
 LDA #$CC
 STA $030C
 LDA #$40
 STA $030B
 LDA #$10
 STA $0304
 LDA #$27
 STA $0305
 LDA #$7F
 STA $030E
 LDA #$D2
 STA $030E
 LDX #0
z0: TXA
 EOR #$5A
 STA $00,X
 INX
 BNE z0
 STX $06
 STX $07
 STX $0A
 STX $0E
 LDA #$08
 STA $0B
 LDX #0
cp: LDA ovl,X        ; the overlay test runs from RAM
 STA $0600,X
 INX
 BNE cp
 LDX #13
ps: LDA psgi,X
 TAY
 JSR psg
 DEX
 BPL ps
 CLI
main: JSR screen
 JSR sound
 JSR keys
 JSR walk
 JSR io
 JSR ext
 INC $0E
 LDA $0E
 AND #3
 BNE main
 JSR mode
 JMP main
rnd: ASL $00
 ROL $01
 ROL $02
 ROL $03
 BCC r1
 LDA $00
 EOR #$B7
 STA $00
 LDA $01
 EOR #$1D
 STA $01
 LDA $02
 EOR #$C1
 STA $02
 LDA $03
 EOR #$04
 STA $03
r1: LDA $00
 RTS
add: CLC             ; every value the program reads goes into the sum, and the sum to RAM
 ADC $06
 STA $06
 LDA $07
 ADC #0
 ASL
 ADC #0
 EOR $06
 STA $07
 STA $0480
 RTS
psg: STX $0308       ; register X, value Y
 STX $030F
 LDA #$EE
 STA $030C
 LDA #$CC
 STA $030C
 STY $030F
 LDA #$EC
 STA $030C
 LDA #$CC
 STA $030C
 RTS
rdpsg: STX $030F     ; register X into the sum
 LDA #$EE
 STA $030C
 LDA #$CC
 STA $030C
 LDA #0
 STA $0303
 LDA #$CE
 STA $030C
 LDA $030F
 PHA
 LDA #$CC
 STA $030C
 LDA #$FF
 STA $0303
 PLA
 JMP add
sound: JSR rnd
 AND #7
 TAX
 JSR rnd
 TAY
 JSR psg
 JSR rnd
 AND #3
 CLC
 ADC #8
 TAX
 JSR rnd
 AND #$1F
 TAY
 JSR psg
 LDX #13
 JSR rnd
 AND #15
 TAY
 JSR psg
 LDX #7
 JSR rnd
 ORA #$40
 AND #$7F
 TAY
 JSR psg
 JSR rnd
 AND #13
 TAX
 JMP rdpsg
screen: LDY #0
 JSR rnd
 STA $08
 AND #15
 TAX
 LDA pages,X
 STA $09
s1: JSR rnd
 AND #$67
 STA ($08),Y         ; ink, flash and characters, never paper's or the mode's attributes here
 TAX
 JSR rnd
 AND #$77
 CMP #$18
 BCS s2
 LDA #$55
s2: INY
 STA ($08),Y
 LDA ($08),Y
 JSR add
 INY
 INY
 CPY #96
 BCC s1
 RTS
mode: JSR rnd        ; a mode attribute at the first line's left edge: text or HIRES, 50 or 60 Hz
 AND #7
 ORA #$18
 STA $BB80
 STA $A000
 STA $BF68
 RTS
keys: JSR rnd
 TAY
 LDX #14
 JSR psg
 LDX #7
k1: TXA
 ORA $11
 STA $0300
 NOP
 NOP
 NOP
 NOP
 LDA $0300
 JSR add
 DEX
 BPL k1
 RTS
walk: LDY #0
 LDA $0A
 STA $08
 LDA $0B
 STA $09
w1: JSR rnd
 ORA #$40            ; no attribute: see the bench about what the picture shows while a loader runs
 STA ($08),Y
 EOR ($08),Y
 JSR add
 INY
 CPY #40
 BNE w1
 LDA $0A
 CLC
 ADC #$FB
 STA $0A
 LDA $0B
 ADC #1
 CMP #$98
 BCC w2
 LDA #$08
w2: STA $0B
 RTS
io: LDA $0304
 JSR add
 LDA $0305
 JSR add
 LDA $0308
 JSR add
 LDA $0309
 JSR add
 LDA $030D
 JSR add
 LDA #$FF
 STA $0308
 STA $0309
 LDA #$40            ; port A as input: the joystick adapters
 STA $0303
 LDA #$50
 STA $0300
 LDA $030F
 JSR add
 LDA #$80
 STA $0303
 LDA #$40
 STA $0300
 LDA $030F
 JSR add
 LDA #$FF
 STA $0303
 LDA #$40
 STA $11             ; the tape motor stays on
 LDA $E6CE           ; Fast tape: the operand that is the next byte of the tape
 JSR add
 LDA $E735
 JSR add
 LDA $0E
 AND #7
 CMP #5
 BNE i1
 LDA #1
 STA $C000           ; Ultra tape: the next segment
 NOP
 LDA $02A9
 JSR add
 LDA $02AC
 JSR add
 LDA #0
 STA $C000
i1: RTS
irq: PHA
 LDA $030D        ; the tape's edges (CB1) interrupt too: clear them all, or the program never gets on
 STA $0483
 STA $030D
 INC $0481
 PLA
 RTI
nmi: INC $0482
 RTI
ovl: LDA #$80        ; $0600: the RAM under the ROM, then the Microdisc's ROM
 STA $0314
 LDX #0
o1: TXA
 EOR $00
 STA $C100,X
 STA $F100,X
 EOR $C100,X
 CLC
 ADC $F100,X
 ADC $06
 STA $06
 INX
 BNE o1
 LDA #0
 STA $0314
o2: LDA $E040,X
 CLC
 ADC $06
 STA $06
 INX
 BNE o2
 LDA #$82
 STA $0314
 RTS
psgi: !b 80,60,90,30,20,10,7,$78,15,15,16,0,3,14
pages: !b $BB,$BC,$BD,$BE,$BF,$A0,$A8,$B0,$B4,$B5,$B6,$B8,$A4,$AC,$BB,$BE
"""
# the Microdisc: seek, read or write a sector, step, READ ADDRESS; every register read is added
MD = """
ext: LDA $0E
 AND #7
 CMP #3
 BEQ e0
 RTS
e0: SEI
 JSR $0600
 LDA $0E
 AND #$10
 ORA #$82
 STA $0314
 LDX #0
e1: LDA $0310        ; ready?
 LSR
 BCC e2
 INX
 BNE e1
e2: JSR rnd
 AND #3
 STA $0313
 LDA #$18
 JSR cmd
 JSR rnd
 AND #3
 CLC
 ADC #1
 STA $0312
 LDA $0E
 AND #$08
 BNE e5
 LDA #$80
 JSR go
e3: JSR drq
 BCS e6
 LDA $0313
 JSR add
 JMP e3
e5: LDA #$A0
 JSR go
e4: JSR drq
 BCS e6
 JSR rnd
 STA $0313
 JMP e4
e6: LDA $0310
 JSR add
 LDA $0311
 JSR add
 LDA $0312
 JSR add
 LDA #$C0
 JSR go
e7: JSR drq
 BCS e8
 LDA $0313
 JSR add
 JMP e7
e8: LDA #$D0
 STA $0310
 CLI
 RTS
cmd: JSR go
c1: LDA $0314        ; bit 7 low: the interrupt
 BMI c1x
 LDA $0310
 JMP add
c1x: INX
 BNE c1
 INY
 CPY #30
 BNE c1
 RTS
go: STA $0310
 LDX #0
 LDY #0
 RTS
drq: LDX #0          ; carry set: the command is over
 LDY #0
d1: LDA $0318
 BPL d3
 LDA $0314
 BPL d2
 INX
 BNE d1
 INY
 CPY #100
 BNE d1
d2: SEC
 RTS
d3: CLC
 RTS
"""
# the Pravetz drive: motor, head steps, 2000 nibbles, the bank ROM; a wait first, so that the track is in the buffer
PR = """
ext: LDA $0E
 AND #7
 CMP #3
 BEQ p8
 RTS
p8: SEI
 LDA $0319
 LDA $031A
 LDA $0E
 LSR
 LSR
 LSR
 AND #3
 ASL
 TAX
 STA $0311,X
 JSR wait
 STA $0310,X
 LDA $031E
 LDA $0E
 AND #$08
 BEQ p0
 LDY #0              ; 200 bytes written: the sixth soft switch, then the data latch every 32 cycles
p5: LDA #$D5
 STA $031D
 LDA $031C
 STY $031F
 LDA $031C
 NOP
 NOP
 INY
 CPY #200
 BNE p5
 LDA $031E
p0: LDY #0
p1: LDX #8
p2: LDA $031C
 JSR add
 INY
 BNE p2
 DEX
 BNE p2
 LDA $0E
 AND #$10
 BEQ p3
 LDA $0318
p3: LDX #0
p4: LDA $0320,X
 JSR add
 INX
 CPX #$D0
 BNE p4
 STA $0382
 LDA $0340
 JSR add
 STA $0380
 CLI
 RTS
wait: LDA #60
 STA $12
q1: LDY #0
q2: DEY
 BNE q2
 DEC $12
 BNE q1
 RTS
"""

def text(up):
    """One Verilog text for each core: upstream's (module names with up_) and the port's, on the same stand-ins."""
    def nl(f):
        n = open(f).read()
        n, k = re.subn(r'(?ms)^(module (\w+)_Bprom\b.*?\);\n).*?^endmodule', lambda m: m.group(1) +
            '  reg [7:0] m [0:16383]; reg [7:0] rom_q;\n  initial $readmemh("rom.hex", m);\n  assign data = rom_q;\n'
            '  always @(posedge clk) rom_q <= m[%s];\nendmodule' %
            ('{5\'h13, bank, addr}' if 'bank' in m.group(1) else '{1\'b1, addr}' if '[12:0] addr' in m.group(1) else 'addr'), n)
        if k != 5: sys.exit('FAIL oric_lock: %d ROMs in %s' % (k, f))
        n = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', n)
        n = re.sub(r"(\d+)'b[Xx]+\b", r"\1'b0", n)
        n = re.sub(r'(?m)^( *reg +(?:\[[^]]+\] +)?[A-Za-z_]\w*) *;', r'\1 = 0;', n)
        return '`begin_keywords "1364-2005"\n' + n + '`end_keywords\n'
    n = nl(OUT + '/up.v')
    n = re.sub(r'\bCLK_IN\b', 'clk_in', n).replace('.MIX(', '.mix(').replace('.A(PSG', '.a(PSG').replace('.B(PSG', '.b(PSG').replace('.C(PSG', '.c(PSG')
    open(OUT + '/up_nl.v', 'w').write(n)
    open(OUT + '/a5_nl.v', 'w').write(nl(OUT + '/a5.v'))
    # upstream's floppy controller with its declarations at the top, as in oric_fdc.sh
    t = open('rtl/wd1793.sv', newline='').read().replace('\r\n', '\n')
    i = t.index('generate\n\tif(EDSK) begin')
    low, k = re.subn(r'`ifndef MISTER_DE25\n\t\treg  \[7:0\] spt_addr;\n`endif\n', '', t[i:])
    if k != 1: sys.exit('FAIL oric_lock: wd1793.sv has changed')
    open(OUT + '/up_wd1793.sv', 'w').write(t[:i].replace('MISTER_DE25', 'WD_TOP') + low)
    s = open(up + '/Oric.sv', newline='').read().replace('\r\n', '\n')
    # wires that upstream assigns in a clocked block: registers for Verilator
    for a, b in (('wire tape_clk;', 'reg tape_clk;'), ('wire [15:0] spram_addr;', 'reg [15:0] spram_addr;'), ('wire  [7:0] spram_d;', 'reg [7:0] spram_d;'),
                 ('wire        spram_we;', 'reg spram_we;'), ('reg   [7:0] ram_q;', 'wire [7:0] ram_q;'), ('reg         fdd_busy;', 'wire fdd_busy;')):
        if s.count(a) != 1: sys.exit('FAIL oric_lock: Oric.sv has %d of %s' % (s.count(a), a))
        s = s.replace(a, b)
    open(OUT + '/up_Oric.sv', 'w').write(s)
    j = open(up + '/rtl/joystick.sv', newline='').read().replace('\r\n', '\n')
    open(OUT + '/up_joystick.sv', 'w').write(re.sub(r'(?m)^(\s*output)\s+(?=\[7:0\])', r'\1 reg ', j))

if sys.argv[2] == 'text':
    text(sys.argv[3]); sys.exit(0)
ARM = sys.argv[2]
rom = bytearray(R.randrange(256) for _ in range(16384))
sym = {}
code = asm(PROG + (PR if ARM == 'pravetz' else MD), 0xC100, sym)
assert len(code) < 0x1F00                               # below the tape patches at E6C9
rom[0x100:0x100 + len(code)] = code
for i, v in enumerate((sym['nmi'], sym['reset'], sym['irq'])): rom[0x3FFA + 2*i:0x3FFC + 2*i] = bytes((v & 255, v >> 8))
def hexf(n, b): open(OUT + '/' + n, 'w').write('\n'.join('%02x' % x for x in b) + '\n')
hexf('rom.hex', rom)
TRK, SEC = 4, 5; TS = 256 + SEC*256
d = bytearray(256 + 2*TRK*TS); d[0:16] = b'EXTENDED CPC DSK'; d[48] = TRK; d[49] = 2
for k in range(2*TRK):
    d[52 + k] = TS >> 8; a = 256 + k*TS; d[a+16] = k >> 1; d[a+17] = k & 1; d[a+20] = 1; d[a+21] = SEC
    for s in range(SEC): d[a+24+8*s:a+32+8*s] = bytes((k >> 1, k & 1, s + 1, 1, 0, 0, 0, 1))
    d[a+256:a+TS] = bytes(R.randrange(256) for _ in range(SEC*256))
if ARM == 'pravetz': d = bytearray(R.randrange(128, 256) for _ in range(35*13*512))
hexf('disk.hex', d + bytes(262144 - len(d)))
t = b''
for k in range(4):
    a, n = 0x1000 + 0x1800*k, 600 + 900*k
    t += b'\x16\x16\x16\x16\x24\0\0' + bytes((0x80, 0, a + n >> 8, a + n & 255, a >> 8, a & 255, 0)) + b'SEG%d\0' % k + bytes(R.randrange(256) | 0x40 for _ in range(n + 1))
hexf('tape.hex', t + bytes(16384 - len(t)))
print('oric_lock: %s, program of %d bytes, tape of %d' % (ARM, len(code), len(t)))
open(OUT + '/sizes', 'w').write('+disk=%d +tape=%d\n' % (len(d), len(t)))
