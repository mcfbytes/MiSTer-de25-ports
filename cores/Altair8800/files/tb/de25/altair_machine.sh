#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# altair_machine_tb.sv: this branch's machine against upstream's, clock by clock, and what programs do on it.
#   altair_machine.sh                the four arms (panel, run, rand, serial), one after another, JOBS at a time
#   altair_machine.sh faults         plants each fault below, one copy each, and demands that some arm prints a difference
#   altair_machine.sh enables [A B]  for each `if (cen)`, or for number A to B: takes it away. Where no arm sees that, the
#                                    block is also stopped for good, and that must be seen: then the arms do read the block, and
#                                    a clock too many while the machine is OFF is harmless there (de25/NOTES.md, "Checks")
# Faults: uart (its enable on every clock), divider (no enable), load (the program file at the CPU's address), latch (a RAM's
# byte not held), turnmon (the ROM not on the bus).
# usage: tb/de25/altair_machine.sh [faults | enables [A B]]   (Verilator 5; minutes)
# env: DE25_TB_OUT (default tb/out/de25), BASE (upstream's commit or a directory with its text), SEEDS (default "1"),
#      REAL=1 (the machine's own software in place of altair_prog.py's programs), JOBS (default 2)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/altair_machine; mkdir -p "$O"; O=$(cd "$O" && pwd)
RTL="rtl/core/debounce_pb.v rtl/core/deposit.v rtl/core/deposit_next.v rtl/core/examine.v rtl/core/examine_next.v rtl/core/frequency_divider.v
rtl/core/jmp_boot.v rtl/core/mc6850.v rtl/core/ram_memory.v rtl/core/reset.v rtl/core/sense_switch.v rtl/core/simpleuart.v rtl/core/vm80a.v
rtl/core/altair.sv rtl/roms/altair/turnmon_mem.v rtl/roms/altair/samples_mem_bin_io.sv de25/rtl/altair_ram_a5.sv"
SEEDS=${SEEDS:-1}

setup() { # DIR: both texts and the programs
	rm -rf "$1"; mkdir -p "$1/rtl"
	python3 -B -I tb/de25/altair_upstream.py "$1" ${BASE:-} > "$1/setup.log"
	for f in $RTL; do cp "$f" "$1/rtl/"; done
	for s in $SEEDS; do
		mkdir -p "$1/p$s"
		if [ "${REAL:-0}" = 1 ]; then python3 -B -I tb/de25/altair_prog.py "$1/p$s" "$s" >> "$1/setup.log"
		else python3 -B -I tb/de25/altair_prog.py "$1/p$s" "$s" "$1/upstream.sv" "$1/rtl/turnmon_mem.v" >> "$1/setup.log"; fi
	done
}
build() { # DIR
	verilator --binary --timing -j 1 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-DMISTER_DE25=1 --default-language 1800-2017 --timescale 1ns/1ps --top-module altair_machine_tb --Mdir "$1/obj" \
		tb/de25/altair_machine_tb.sv "$1/upstream.sv" "$1"/rtl/*.v "$1"/rtl/*.sv > "$1/build.log" 2>&1 < /dev/null ||
		{ tail -30 "$1/build.log"; echo "altair_machine: FAIL (build $1)"; return 1; }
}
arm() { # DIR ARM SEED
	"$1/obj/Valtair_machine_tb" "+arm=$2" "+dir=$1/p$3" "+real=${REAL:-0}" "+verilator+seed+$3" > "$1/$2$3.log" 2>&1 < /dev/null || true
}
plant() { # DIR FILE SED
	cp "$1/rtl/$2" "$1/before"; sed -i "$3" "$1/rtl/$2"
	if cmp -s "$1/before" "$1/rtl/$2"; then echo "FAIL altair_machine: the fault changed nothing in $2"; return 1; fi
}
one() { # NAME: one fault; its verdict is a line of DIR/verdict
	d=$O/f_$1; setup "$d"
	case $1 in
	uart) plant "$d" altair.sv 's/\.cen(cen & sio_rise)/.cen(cen)/' ;;
	divider) plant "$d" frequency_divider.v 's/else if (cen)/else/' ;;
	load) plant "$d" samples_mem_bin_io.sv 's/\.wa(load ? ioctl_addr\[ADDR_WIDTH-1:0\] : addr)/.wa(addr)/' ;;
	latch) plant "$d" altair_ram_a5.sv 's/assign q = rd_d ? m : hold;/assign q = m;/' ;;
	turnmon) plant "$d" altair.sv 's/idata = turnmon_out;/idata = 8'"'h00"';/' ;;
	[es][0-9]*) python3 -B -I - "$d/rtl" "${1#?}" "$1" <<'PY'
import re, sys
root, n = sys.argv[1], int(sys.argv[2]) - 1
import os
sites = [(f, m) for f in sorted(os.listdir(root)) for m in re.finditer(r'if \(cen( & rd)?\)', open(root + '/' + f).read())]
f, m = sites[n]
t = open(root + '/' + f).read()
open(root + '/' + f, 'w').write(t[:m.start()] + ('if (0)' if sys.argv[3][0] == 's' else 'if (rd)' if m[1] else 'if (1)') + t[m.end():])
print('%s:%d' % (f, t[:m.start()].count('\n') + 1), file=open(root + '/../what', 'w'))
PY
	;;
	*) echo "unknown fault $1"; return 1 ;;
	esac
	build "$d" || { echo "FAIL $1: does not build" > "$d/verdict"; return 0; }
	for a in rand serial run panel; do
		arm "$d" $a 1
		if grep -q "^altair_machine $a: FAIL" "$d/$a"1.log && grep -q '^DIFF ' "$d/$a"1.log; then
			echo "ok   fault $1 $(cat "$d/what" 2>/dev/null): caught by $a" > "$d/verdict"; return 0
		fi
	done
	case $1 in
	e*) one "s${1#e}"
		if grep -q '^ok ' "$O/f_s${1#e}/verdict"; then
			echo "ok   enable $1 $(cat "$O/f_$1/what"): harmless without; stopped, $(sed 's/.*: //' "$O/f_s${1#e}/verdict")" > "$O/f_$1/verdict"
		else echo "FAIL enable $1 $(cat "$O/f_$1/what"): nothing sees this block" > "$O/f_$1/verdict"; fi ;;
	*) echo "FAIL fault $1 $(cat "$d/what" 2>/dev/null): not caught" > "$d/verdict" ;;
	esac
}
pool() { # runs the commands on stdin, JOBS at a time
	xargs -P "${JOBS:-2}" -I{} sh -c "sh '$0' {} || echo 'FAIL {}'" ; }

case ${1:-} in
one) one "$2"; cat "$O/f_$2/verdict" ;;
arm) arm "$O/base" "$2" "$3"; grep -vE '^- ' "$O/base/$2$3.log" | tail -25 ;;
'')
	setup "$O/base"; cat "$O/base/setup.log"; build "$O/base"
	for s in $SEEDS; do for a in panel run rand serial; do echo "arm $a $s"; done; done | pool
	n=0; w=0
	for s in $SEEDS; do for a in panel run rand serial; do w=$((w+1)); grep -q "^altair_machine $a: PASS" "$O/base/$a$s.log" && n=$((n+1)); done; done
	[ $n = $w ] && echo "altair_machine: PASS ($n arms)" || { echo "altair_machine: FAIL ($n of $w arms passed)"; exit 1; } ;;
faults|enables)
	rm -rf "$O"/f_*
	SEEDS=1 sh "$0" > "$O/unfaulted.log" 2>&1 || { tail -20 "$O/unfaulted.log"; echo "altair_machine $1: FAIL (the unfaulted machine does not pass)"; exit 1; }
	if [ "$1" = faults ]; then L="uart divider load latch turnmon"
	else c=$(for f in $RTL; do grep -oE 'if \(cen( & rd)?\)' "$f" || :; done | wc -l); L=$(seq "${2:-1}" "${3:-$c}" | sed 's/^/e/'); fi
	for f in $L; do echo "one $f"; done | pool > "$O/$1.log"
	cat "$O/$1.log"
	n=$(grep -c '^ok ' "$O/$1.log" || :); w=$(echo "$L" | wc -w)
	[ "$n" = "$w" ] && echo "altair_machine $1: PASS ($n of $w, $(grep -c 'harmless without' "$O/$1.log" || :) of them harmless)" || { echo "altair_machine $1: FAIL ($n of $w caught)"; exit 1; } ;;
*) echo "usage: altair_machine.sh [faults | enables]"; exit 1 ;;
esac
