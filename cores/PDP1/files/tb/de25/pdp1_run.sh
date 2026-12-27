#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# PDP1.sv's emu under a stub pll and hps_io (pdp1_run_tb.sv): the start-up memory's program, the three screens, then a paper
# tape in RIM mode with the CPU running it, as the DE10 reads the text and as the DE25 does. A hash of the picture and of the
# main memory must agree frame by frame. The console's bit numbers, undefined upstream from column 32 on, are taken modulo 32
# in the DE10's copy. TAPE own: programs of pdp1_prog.py in place of Spacewar and the tape. F: three planted faults (a ring
# one short, tape words not written, a console bit off by one) must be found.
# usage: tb/de25/pdp1_run.sh [TAPE [FRAMES [F]]]   (default paper_tapes/spacewar4.1.rim 40, about 100 million clocks for each
#        build; needs Verilator 5)   env: DE25_TB_OUT (default tb/out/de25), GAP (clocks between two bytes, default 5)
set -eu
TAPE=${1:-paper_tapes/spacewar4.1.rim} FRAMES=${2:-40} FAULTS=${3:-}
. "$(dirname "$0")/pdp1_lib.sh"
if [ "$TAPE" = own ]; then python3 -I tb/de25/pdp1_prog.py "$O"; TAPE=$O/own.rim; fi
TB="tb/de25/pdp1_models.sv tb/de25/pdp1_run_tb.sv"
SRC="src/cpu.v src/keyboard.v src/pdp1_vga_crt.v src/pdp1_vga_typewriter.v PDP1.sv"
python3 -I - "$O" <<'PYEOF'
import sys
t = open('src/pdp1_vga_console.v').read()
n = 0
for e in ("width - 1'b1 + bulb_x - current_x[9:5] + bulb_y - current_y[9:5]", "width - 1'b1 - current_x[9:5] + bulb_x", "width - 1'b1 - current_y[9:5] + bulb_y"):
    n += t.count('register[' + e + ']')
    t = t.replace('register[' + e + ']', "register[5'(" + e + ')]')
assert n == 5, 'the console has changed: %d' % n
open(sys.argv[1] + '/console_de10.v', 'w').write(t)
PYEOF
# shellcheck disable=SC2086
build de10 pdp1_run_tb -DPDP1_M10K src/definitions.v $TB "$O/memory.v" "$O/console_de10.v" $SRC
# MEM CONSOLE KEYBOARD: this board's text, or a faulted copy of one file
a5() { # shellcheck disable=SC2086
	build "$1" pdp1_run_tb -DMISTER_DE25 $TB de25/rtl/ram_a5.sv "$2" "$3" $SRC; }
MEM=de25/rtl/pdp1_mem_a5.sv CON=src/pdp1_vga_console.v
a5 de25 $MEM $CON
run() {
	"$O/$1.obj/tb" "+tape=$TAPE" "+frames=$FRAMES" "+gap=${GAP:-5}" > "$O/$1.log" 2>&1 || echo "$1 stopped: $(tail -1 "$O/$1.log")"
	grep '^frame' "$O/$1.log" > "$O/$1.frames" || echo "$1 printed no frame"
}
ARMS="de10 de25"
if [ "$FAULTS" = F ]; then
	sed "s/ptr + 10'd2;/ptr + 10'd3;/" $MEM > "$O/ring.sv"
	sed "s/.wren_a(wren_a | wren_b)/.wren_a(wren_a)/" $MEM > "$O/tape.sv"
	sed "s/ n = width - 1'b1/ n = width/" $CON > "$O/console.sv"
	for f in ring tape; do ! cmp -s "$O/$f.sv" $MEM || bad "fault $f changes nothing"; a5 $f "$O/$f.sv" $CON; done
	! cmp -s "$O/console.sv" $CON || bad "fault console changes nothing"
	a5 console $MEM "$O/console.sv"
	ARMS="$ARMS ring tape console"
fi
# shellcheck disable=SC2086
for a in $ARMS; do echo $a; done > "$O/arms"
while read -r a; do run "$a" & done < "$O/arms"
wait
for a in de10 de25; do
	grep -E '^(tape|FAIL|END|saw)' "$O/$a.log" | sed "s/^/$a: /"
	grep -q '^END 0 failures' "$O/$a.log" || bad "$a"
	[ "$(wc -l < "$O/$a.frames")" = $((17 + FRAMES)) ] || bad "$a printed $(wc -l < "$O/$a.frames") frames"
done
cmp "$O/de10.frames" "$O/de25.frames" && echo "the two builds agree, $(wc -l < "$O/de25.frames") frames" || bad "the two builds differ"
[ "$(cut -d' ' -f6 "$O/de25.frames" | sort -u | wc -l)" -gt $((FRAMES / 2)) ] || bad "the picture stands still"
grep -q '^window 1024 x 1024$' "$O/de10.log" || bad "the DE10's window: $(grep '^window' "$O/de10.log")"
grep -q '^window 1280 x 1024$' "$O/de25.log" || bad "the DE25's window: $(grep '^window' "$O/de25.log")"
sed 1,2d "$O/arms" > "$O/faults"
while read -r f; do
	n=$(diff "$O/de10.frames" "$O/$f.frames" | grep -m 1 '^>' || true)
	if [ -n "$n" ]; then echo "fault $f: found, first $n"; else bad "fault $f was not found"; fi
done < "$O/faults"
finish
