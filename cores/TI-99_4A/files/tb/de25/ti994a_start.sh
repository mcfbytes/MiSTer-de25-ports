#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A start of the whole core with old data in the SDRAM (de25/NOTES.md, "Old memory"): Ti994a.sv and the console's netlist
# in Verilator (ti994a_start_tb.sv). Below 2 MB only the file and zeros may be left when the machine starts.
# usage: tb/de25/ti994a_start.sh               a file of random bytes: no ROM needed; planted faults, each must fail
#        tb/de25/ti994a_start.sh boot FILE     FILE is a boot0.rom (never in this repository): the title screen must stand
#                                              after 84 frames whatever the memory held, and not without the clearing
# env: DE25_TB_OUT, JOBS (default 2); verilator and ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl python3; do command -v $t >/dev/null || { echo "ti994a_start.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ti994a_start.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "$O"' EXIT
sh tb/de25/ti994a_ghdl.sh netlist "$O/core.vg" > "$O/ghdl.log" || { cat "$O/ghdl.log"; echo "FAILED: ti994a_start, no netlist"; exit 1; }
net() { sed -n "s/^ *assign $1 = \(n[0-9]*\);.*/\1/p" "$O/core.vg"; }
S=$(net cpu_state); N=$(net cpu_state_next)
[ -n "$S" ] && [ -n "$N" ] || { echo "FAILED: ti994a_start, the CPU's state is not in the netlist"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
printf '#include "Vtb.h"\n#include "verilated.h"\nint main(int c,char**v){Verilated::commandArgs(c,v);Vtb t;while(!Verilated::gotFinish()){t.clk=1;t.eval();t.clk=0;t.eval();}t.final();}\n' > "$O/main.cpp"
build() { # NAME [SED-EXPRESSION]: the core, or a copy of Ti994a.sv with a planted fault
	sed "${2:-}" Ti994a.sv > "$O/$1.sv"
	if [ -n "${2:-}" ] && cmp -s Ti994a.sv "$O/$1.sv"; then echo "FAIL $1: the edit matched nothing"; return 1; fi
	verilator --cc --exe --build -j "${JOBS:-2}" -O3 --x-assign 0 --x-initial 0 --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-CFLAGS -O2 -DMISTER_DE25=1 -DMISTER_LW=1 "-DCPU_STATE=$S" "-DCPU_NEXT=$N" +1364-2005ext+vg -I"$O" -I. -Irtl/tipi -Isys --top-module tb \
		--Mdir "$O/obj_$1" -o "$O/$1" "$O/main.cpp" tb/de25/ti994a_start_tb.sv "$O/$1.sv" de25/rtl/sdram_a5.sv de25/rtl/ram_a5.sv de25/rtl/fdc1772_dpram_a5.sv \
		rtl/tipi/tipi_top.v rtl/multiplier.v rtl/mecmouse.v rtl/fdc1772/fdc1772.sv rtl/fdc1772/floppy.v "$O/core.vg" > "$O/$1.build" 2>&1 \
		|| { echo "FAIL $1: did not build"; grep -A3 '%Error' "$O/$1.build" | head; return 1; }
}
fail=0; n=0; m=0
good() { # ARGUMENTS
	n=$((n + 1)); "$O/core" +file="$F" $1 > "$O/log" 2>&1 || true
	if grep -q '^ok' "$O/log" && ! grep -q '^FAIL\|%Error' "$O/log"; then echo "$1: $(grep '^ok' "$O/log" | tail -1 | cut -c6-)"; else echo "FAIL $1"; tail -5 "$O/log"; fail=1; fi
}
bad() { # NAME ARGUMENTS WANTED SED-EXPRESSION
	m=$((m + 1)); build "$1" "$4" || { fail=1; return 0; }
	"$O/$1" +file="$F" $2 > "$O/log" 2>&1 || true
	w=$(grep -m1 "^FAIL.*$3" "$O/log" || true)
	if [ -n "$w" ]; then echo "ok   fault $1: $w"; else echo "FAIL fault $1: not caught"; tail -3 "$O/log"; fail=1; fi
}
old='s/^reg  *clearing = 1;/reg clearing = 0;/'
build core || { echo "FAILED: ti994a_start"; exit 1; }
if [ "${1:-}" = boot ]; then
	F=${2:?a boot0.rom}
	# FFC0 at >83D6 is what a cartridge of another console left there: the console blanks its screen 32 frames after the title
	for a in "+word=0000" "+word=ffc0" "+word=aa02" "+seed=1"; do good "$a +cs=0 +start=300000 +frames=84"; grep -h '^ok.*hash' "$O/log" | sed 's/.*hash //' >> "$O/hash" || true; done
	[ "$(sort -u "$O/hash" | wc -l)" = 1 ] || { echo "FAIL the pictures differ"; fail=1; }
	bad no_clearing "+word=ffc0 +cs=0 +start=300000 +frames=84" "picture" "$old"
else
	F=$O/file; python3 -I -c "import random,sys; random.seed(9); open(sys.argv[1],'wb').write(b'\x01'+random.randbytes(196607))" "$F"
	for g in 4 5 6 7; do for c in 0 60; do good "+gap=$g +cs=$c +seed=$((g * 8 + c)) +start=14000"; done; done    # the file comes first
	good "+gap=5 +cs=0 +seed=3 +start=20000000"; good "+gap=5 +cs=60 +word=ffc0 +start=20000000"                  # the clearing ends first
	bad no_clearing "+seed=5 +cs=0" "old words" "$old"
	bad reads_during_file "+seed=5 +cs=0" "reads by the CPU" 's/~ram_ce_n & ~ioctl_download & ~clearing/~ram_ce_n \& ~clearing/'
	bad one_word_short "+seed=5 +cs=0" "old words" "s/clear_n == 21'h0FFFFF/clear_n == 21'h0FFFFE/"
fi
[ $fail = 0 ] && echo "PASSED: ti994a_start ${1:-}, $n starts, $m planted faults caught" || { echo "FAILED: ti994a_start ${1:-}"; exit 1; }
