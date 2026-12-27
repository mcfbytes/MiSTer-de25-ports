#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The real Mega Drive (rtl/nuked-md) under Verilator with a small program made here (68000 loops, DMA with the display off and
# on, H32 and H40, CRAM, VSRAM, the Z80 through its bank window):
#   1  the DE25 text with de25/rtl/md_ram_a5.sv does what the DE10 text does, event for event and clock for clock
#   2  so it does with every cartridge read at the latest clock de25/rtl/sdram_a5.sv gives (md_sdram.sh: ack at 16, data
#      two clocks on: 18), and with each read's clock drawn between 9 and 18; the control: at 24 it does not
#   3  the region switch's hold: every master gives the bus up, nobody uses it until the release, and the machine goes on
#      with the same writes in the same order
# usage: tb/de25/md_machine.sh [build | trace | hold]   all three without an argument; build makes the two programs and keeps
#        them in DE25_TB_OUT/md_machine for the other two (it takes minutes, and so do they)
# needs verilator >= 5 and a C++ compiler on PATH; env DE25_TB_OUT, MD_BASE (c6efd16), CLOCKS
set -eu
cd "$(dirname "$0")/../.."
BASE=${MD_BASE:-c6efd16}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=${DE25_TB_OUT:-tb/out/de25}/md_machine; what=${1:-all}
case $what in all|build) rm -rf "$O"; mkdir -p "$O";; esac
O=$(cd "$O" && pwd); [ "$what" != all ] || trap 'rm -rf "$O"' EXIT
root=$PWD; fail=0; C=${CLOCKS:-3200000}
# the machine lets the 68000 go after 1.78 million clocks: a shorter run compares nothing
[ "$C" -ge 2400000 ] || { echo "FAILED md_machine: CLOCKS below 2400000"; exit 1; }
if [ "$what" = all ] || [ "$what" = build ]; then
python3 -I - "$O/rom.hex" <<'PY'
import random, struct, sys
random.seed(1)
rom = bytearray(random.randbytes(0x20000))
def w(a, *ws):
    for x in ws:
        rom[a:a+2] = struct.pack('>H', x & 0xffff); a += 2
    return a
for i in range(64): w(i*4, 0, 0x0400)            # every vector: an RTE at 0x400
w(0, 0x00FF, 0xF000); w(4, 0, 0x0200); w(0x400, 0x4E73)
a = 0x200
def e(*ws):
    global a
    a = w(a, *ws)
e(0x46FC, 0x2700, 0x41F9, 0x00C0, 0x0004, 0x43F9, 0x00C0, 0x0000)                  # move #2700,sr; lea ctrl,a0; lea data,a1
for r in (0x8004, 0x8114, 0x8230, 0x8407, 0x8578, 0x8700, 0x8B00, 0x8C81, 0x8D3F, 0x8F02, 0x9001): e(0x30BC, r)
e(0x33FC, 0x0100, 0x00A1, 0x1100, 0x33FC, 0x0100, 0x00A1, 0x1200, 0x0839, 0x0000, 0x00A1, 0x1100, 0x66F6)   # the Z80's bus
z = [0xF3, 0x21, 0x00, 0x60] + [0xAF, 0x77] * 9 + [0x31, 0xF0, 0x1F]               # di; bank 0; ld sp
z += [0x21, 0x00, 0x90, 0x11, 0x00, 0x10, 0x01, 0x40, 0x00, 0xED, 0xB0, 0x18, 0xF3]  # copy 40h bytes from the bank window, for ever
for i, b in enumerate(z): e(0x13FC, b, 0x00A0, i)
e(0x33FC, 0x0000, 0x00A1, 0x1200, 0x4E71, 0x4E71, 0x4E71, 0x4E71, 0x4E71, 0x4E71, 0x33FC, 0x0000, 0x00A1, 0x1100, 0x33FC, 0x0100, 0x00A1, 0x1200)
loop = a
def dma(src, words, hi, lo):
    s = src >> 1
    for r in (0x9300 | words & 255, 0x9400 | words >> 8, 0x9500 | s & 255, 0x9600 | s >> 8 & 255, 0x9700 | s >> 16 & 127): e(0x30BC, r)
    e(0x20BC, hi, lo)
def rd(src, n):
    e(0x45F9, src >> 16, src & 0xffff, 0x7E00 | n, 0x7000, 0xD05A, 0x51CF, 0xFFFC, 0x33C0, 0x00FF, 0x0010)     # a sum, to RAM
    e(0x4CDA, 0x003F, 0x48F9, 0x003F, 0x00FF, 0x0020)                                                         # movem both ways
e(0x30BC, 0x8114); dma(0x8000, 0x180, 0x4000, 0x0080); rd(0x3000, 40)
e(0x30BC, 0x8154); dma(0xA000, 0x60, 0x4000, 0x0081); rd(0x5002, 40)
dma(0xB000, 0x40, 0xC000, 0x0080); dma(0xB100, 0x28, 0x4000, 0x0090)
e(0x30BC, 0x8C00); dma(0xC000, 0x60, 0x5000, 0x0080); e(0x30BC, 0x8C81)
w(a, 0x6000, loop - (a + 2))
open(sys.argv[1], 'w').write('\n'.join('%04x' % struct.unpack_from('>H', rom, i)[0] for i in range(0, len(rom), 2)))
PY
cp rtl/nuked-md/68k_ucode.txt rtl/nuked-md/68k_ncode.txt "$O/"
mkdir "$O/base"; git archive "$BASE" rtl | tar -x -C "$O/base"
build() { # DIR SOURCES...
	d=$1; shift
	verilator --cc --exe --build -j 2 -O3 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN -DM68K_CHEAT -DZ80_CHEAT -DEXT_CLOCKS -Mdir "$O/$d" -CFLAGS -Os \
		--top-module tb "$root/tb/de25/md_machine.cpp" "$root/tb/de25/md_machine_tb.sv" "$@" > "$O/$d.log" 2>&1 || { grep -m5 '%Error\|error:' "$O/$d.log"; echo "FAILED md_machine: $d does not build"; exit 1; }
}
N="tmss vram ym_lib ym3438_ch ym3438_detune ym3438_eg ym3438_fsm ym3438_io ym3438_lfo ym3438_op ym3438_pg ym3438_prescaler ym3438_regs ym3438 ym6045 ym6046 ym7101 z80 68k fc1004 md_board"
new=; old=; for f in $N; do new="$new $root/rtl/nuked-md/$f.v"; old="$old $O/base/rtl/nuked-md/$f.v"; done
cd "$O"
# shellcheck disable=SC2086
build de10 $old "$O/base/rtl/ram_md.v"
# shellcheck disable=SC2086
build de25 -DMISTER_DE25 $new "$root/rtl/ram_md.v" "$root/de25/rtl/md_ram_a5.sv" "$root/de25/rtl/md_hold.sv" "$root/tb/de25/md_syncram_model.sv"
fi
cd "$O"
[ "$what" != build ] || { echo "built"; exit 0; }
if [ "$what" != hold ]; then
ref=$(./de10/Vtb "$C" 9 9 9 0); echo "DE10 text: $ref"
t() { r=$(./de25/Vtb "$C" "$2" "$3" "$4" "$5"); if [ "$r" = "$ref" ]; then echo "$1: the same"; [ "$6" = same ] || fail=1; else echo "$1: differs"; [ "$6" = differs ] || { echo "$r"; fail=1; }; fi; }
t "DE25 text, data at 9" 9 9 9 0 same
t "DE25 text, data at 18" 18 18 18 0 same
t "DE25 text, data between 9 and 18" 18 18 18 1 same
t "control: data at 24" 24 24 24 0 differs
for n in $(echo "$ref" | sed 's/.*reads cpu \([0-9]*\) dma \([0-9]*\) z80 \([0-9]*\).*/\1 \2 \3/'); do [ "$n" -ge 100 ] || { echo "FAIL a master made only $n reads"; fail=1; }; done
case $ref in *"after a write 0") ;; *) echo "FAIL a VRAM row is taken in the clock after a write"; fail=1;; esac
fi
if [ "$what" != trace ]; then
H=$((C * 2)); ./de25/Vtb "$H" 9 9 9 0 seq > /dev/null
for p in 60000 23000; do r=$(./de25/Vtb "$H" 9 9 9 0 seq $p); echo "hold: $r"; case $r in *same) ;; *) fail=1;; esac; done
fi
[ $fail = 0 ] && echo "PASSED: md_machine" || { echo "FAILED: md_machine"; exit 1; }
