# SPDX-License-Identifier: GPL-3.0-or-later
# The test program of tb/de25/tgfx_core.sh, written for this bench: a small HuC6280 assembler and a 32 KB HuCard image.
# Each test stores its number and a pass (1) or fail (0) in CD RAM at bank 0x7F, where the bench watches the bus.
# usage: python3 -I tb/de25/tgfx_prog.py OUT.hex   (one 16-bit word a line, low byte first)
import sys

code, labels, fix = bytearray(), {}, []
ORG = 0xE000

def here(): return ORG + len(code)
def L(n): labels[n] = here()
def b(*v): code.extend(x & 255 for x in v)
def w(v):
    if isinstance(v, str): fix.append((len(code), v, 'abs')); b(0, 0)
    else: b(v, v >> 8)
def rel(op, n): b(op); fix.append((len(code), n, 'rel')); b(0)
def absw(op, v): b(op); w(v)
def blk(op, s, d, n): b(op); w(s); w(d); w(n)        # TII TIN TIA TAI
TII, TIN, TIA, TAI = 0x73, 0xD3, 0xE3, 0xF3
def lda(i): b(0xA9, i)
def ldx(i): b(0xA2, i)
def ldy(i): b(0xA0, i)
def tam(m, bank): lda(bank); b(0x53, 1 << m)
def sta(a): absw(0x8D, a)
def ldaa(a): absw(0xAD, a)
def bne(n): rel(0xD0, n)
def beq(n): rel(0xF0, n)
def jsr(n): absw(0x20, n)
def st0(v): b(0x03, v)
def st1(v): b(0x13, v)
def st2(v): b(0x23, v)
def vdc(r, v): st0(r); st1(v); st2(v >> 8)

SRC, CDR, REP = 0x4000, 0x6000, 0x8000               # ROM banks 1, CD RAM bank 0x68, the report's bank 0x7F
ERR, NUM, TMP, PTR, PT2, CNT, SUM = 0x10, 0x11, 0x12, 0x14, 0x16, 0x18, 0x1A

def begin(n): b(0x64, ERR); lda(n); b(0x85, NUM)     # STZ ERR
def end(): jsr('report')
uid = [0]
def fresh(p): uid[0] += 1; return '%s%d' % (p, uid[0])
def check_x(a, ref):                                 # A already read from A,X; compare with REF,X
    n = fresh('ok'); absw(0xDD, ref); beq(n); b(0xE6, ERR); L(n)

# ---------------------------------------------------------------------------------------------------------------
L('reset')
b(0x78, 0xD4, 0xD8); ldx(0xFF); b(0x9A)              # SEI CSH CLD; TXS
lda(0xFF); b(0x53, 1); lda(0xF8); b(0x53, 2)         # MPR0 I/O, MPR1 RAM
tam(2, 1); tam(3, 0x68); tam(4, 0x7F); tam(5, 0xF7); tam(6, 2)
lda(0); sta(0x0C00); sta(0x1402)
lda(7); sta(0x1402)                                  # interrupts off
# the display on (BG and sprites), so CPU accesses to the VDC wait for its slots
vdc(0x05, 0x00C0); vdc(0x06, 0); vdc(0x07, 0); vdc(0x08, 0); vdc(0x09, 0x0010)
vdc(0x0A, 0x0202); vdc(0x0B, 0x031F); vdc(0x0C, 0x0F02); vdc(0x0D, 0x00EF); vdc(0x0E, 0x0003); vdc(0x0F, 0x0010)
vdc(0x13, 0x0800)                                    # sprite table DMA, repeated every frame
lda(0); sta(0x0400)
L('main')

begin(1)                                             # ROM to CD RAM by TII, then compared
blk(TII, SRC, CDR, 0x0400)
ldx(0); L('t1')
for p in range(4): absw(0xBD, CDR + 256 * p); check_x(0, SRC + 256 * p)
b(0xE8); bne('t1'); end()

begin(2)                                             # ROM to VRAM by TIA against the running display, read back
vdc(0x00, 0x1000); st0(2); blk(TIA, SRC, 0x0002, 0x0200)
vdc(0x01, 0x1000); st0(2); ldx(0); L('t2')
ldaa(0x0002); check_x(0, SRC); b(0xE8)
ldaa(0x0003); check_x(0, SRC); b(0xE8); bne('t2'); end()

begin(3)                                             # VRAM to CD RAM by TAI
vdc(0x01, 0x1000); st0(2); blk(TAI, 0x0002, CDR + 0x800, 0x0100)
ldx(0); L('t3'); absw(0xBD, CDR + 0x800); check_x(0, SRC); b(0xE8); bne('t3'); end()

begin(4)                                             # slow CPU (1.79 MHz) in CD RAM, then fast again
b(0x54); ldx(0); L('t4')
absw(0xBD, SRC + 0x500); absw(0x9D, CDR + 0x500); absw(0xBD, CDR + 0x500); check_x(0, SRC + 0x500)
b(0xE8); bne('t4'); b(0xD4); end()

begin(5)                                             # the colour table: written, read back (9 bits)
lda(0); sta(0x0402); sta(0x0403); ldx(0); L('t5')
absw(0xBD, SRC); sta(0x0404); b(0x29, 1); sta(0x0405); b(0xE8, 0xE0, 64); bne('t5')
lda(0); sta(0x0402); sta(0x0403); ldx(0); L('t5b')
ldaa(0x0404); check_x(0, SRC); ldaa(0x0405); b(0x29, 1, 0x85, TMP); absw(0xBD, SRC); b(0x29, 1, 0xC5, TMP)
beq('t5c'); b(0xE6, ERR); L('t5c'); b(0xE8, 0xE0, 64); bne('t5b'); end()

begin(6)                                             # backup RAM: unlocked, written, read back
lda(0x80); sta(0x1807); ldx(0); L('t6')
absw(0xBD, SRC); absw(0x9D, 0xA000); b(0xE8); bne('t6')
L('t6b'); absw(0xBD, 0xA000); check_x(0, SRC); b(0xE8); bne('t6b'); end()

begin(7)                                             # ADPCM RAM: address, 64 bytes written, read back
lda(0x80); sta(0x180D); lda(0); sta(0x180D); sta(0x1808); sta(0x1809)
lda(3); sta(0x180D); lda(0); sta(0x180D)             # write address
ldx(0); L('t7')
absw(0xBD, SRC); sta(0x180A); L('t7w'); ldaa(0x180C); b(0x29, 4); bne('t7w'); b(0xE8, 0xE0, 64); bne('t7')
lda(0); sta(0x1808); lda(0x0C); sta(0x180D); lda(0); sta(0x180D)   # read address
ldaa(0x180A); L('t7r'); ldaa(0x180C); rel(0x30, 't7r')             # the first read only fills the latch
ldx(0); L('t7b')
ldaa(0x180A); b(0x85, TMP); L('t7v'); ldaa(0x180C); rel(0x30, 't7v')
b(0xA5, TMP); check_x(0, SRC); b(0xE8, 0xE0, 64); bne('t7b'); end()

begin(8)                                             # straight-line ROM code: a read every CPU cycle
ldx(0); L('t8')
for i in range(100): lda(i * 7)
b(0xC9, (99 * 7) & 255); beq('t8a'); b(0xE6, ERR); L('t8a'); b(0xCA); beq('t8b'); absw(0x4C, 't8'); L('t8b'); end()

begin(9)                                             # a SCSI READ of one sector, as a CD BIOS does it
lda(0x81); sta(0x1801); sta(0x1800); ldy(0)
L('t9c')
L('t9q'); ldaa(0x1800); b(0x29, 0xF8, 0xC9, 0xD0); bne('t9q')
absw(0xB9, 'cdb'); sta(0x1801); ldaa(0x1802); b(0x09, 0x80); sta(0x1802)
L('t9a'); ldaa(0x1800); b(0x29, 0x40); bne('t9a')
ldaa(0x1802); b(0x29, 0x7F); sta(0x1802); b(0xC8, 0xC0, 6); bne('t9c')
lda(SRC & 255); b(0x85, PTR); lda(SRC >> 8); b(0x85, PTR + 1); b(0x64, CNT, 0x64, CNT + 1); ldy(0)
L('t9d'); ldaa(0x1800); b(0x29, 0xF8)
b(0xC9, 0xD8); beq('t9s'); b(0xC9, 0xC8); bne('t9d')
ldaa(0x1808); b(0xD1, PTR); beq('t9e'); b(0xE6, ERR); L('t9e')
b(0xC8); bne('t9f'); b(0xE6, PTR + 1); L('t9f')
b(0xE6, CNT); bne('t9d'); b(0xE6, CNT + 1); rel(0x80, 't9d')
L('t9s')                                             # status, then message, each acknowledged
ldaa(0x1801); b(0x85, TMP); jsr('ack')
L('t9m'); ldaa(0x1800); b(0x29, 0xF8, 0xC9, 0xF8); bne('t9m'); jsr('ack')
b(0xA5, CNT); beq('t9g'); b(0xE6, ERR); L('t9g'); b(0xA5, CNT + 1, 0xC9, 8); beq('t9h'); b(0xE6, ERR); L('t9h')
b(0xA5, TMP); beq('t9i'); b(0xE6, ERR); L('t9i'); end()

begin(10)                                            # RAM through every page of the bank, both ways
blk(TII, SRC, 0x2800, 0x0800); ldx(0); L('ta'); absw(0xBD, 0x2F00); check_x(0, SRC + 0x700); b(0xE8); bne('ta'); end()

b(0xEE); w(REP + 0x100); absw(0x4C, 'main')          # INC: a pass over all tests is done

L('ack')
ldaa(0x1802); b(0x09, 0x80); sta(0x1802); L('ack1'); ldaa(0x1800); b(0x29, 0x40); bne('ack1')
ldaa(0x1802); b(0x29, 0x7F); sta(0x1802); b(0x60)
L('report')                                          # REP + number <- 1 when ERR is 0
b(0xA6, NUM); lda(1); b(0xA4, ERR); beq('rep1'); lda(0); L('rep1'); absw(0x9D, REP); b(0x60)
L('cdb'); b(0x08, 0x00, 0x12, 0x34, 0x01, 0x00)
L('irq'); b(0x40)

for at, n, k in fix:
    v = labels[n]
    if k == 'abs': code[at:at + 2] = bytes((v & 255, v >> 8))
    else:
        d = v - (ORG + at + 1); assert -128 <= d < 128, (n, d); code[at] = d & 255
assert len(code) < 0x1FF0, len(code)
rom = bytearray(0x8000)
rom[0:len(code)] = code
for i, v in enumerate((labels['irq'],) * 4 + (labels['reset'],)): rom[0x1FF6 + 2 * i:0x1FF8 + 2 * i] = bytes((v & 255, v >> 8))
x = 0x1234567
for i in range(0x2000, 0x8000):                      # the data banks: a fixed pseudo-random sequence
    x = (x * 1103515245 + 12345) & 0x7FFFFFFF; rom[i] = x >> 16 & 255
open(sys.argv[1], 'w').write(''.join('%02x%02x\n' % (rom[i + 1], rom[i]) for i in range(0, len(rom), 2)))
print('tgfx_prog: %d bytes of code, 10 tests' % len(code))
