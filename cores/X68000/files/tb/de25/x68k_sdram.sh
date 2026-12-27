#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/SDRAMC_a5.vhd on a strict chip model (x68k_sdram_tb.sv) over the phases of the board sweep, then planted faults.
# usage: tb/de25/x68k_sdram.sh [ACCESSES]   (default 20000)   needs GHDL 4, iverilog 12; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/x68k_sdram; mkdir -p "$O"
for t in ghdl iverilog; do command -v $t >/dev/null || { echo "x68k_sdram.sh: needs $t" >&2; exit 2; }; done
run() {   # NAME VHDL PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Px68k_sdram_tb.$p"; done
	if [ ! -f "$O/$(basename "$d").v" ] || [ "$d" -nt "$O/$(basename "$d").v" ]; then
		rm -rf "$O/ghdl"; mkdir -p "$O/ghdl"
		G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl"
		# shellcheck disable=SC2086
		ghdl -a $G "$d"
		# the generics X68K_top gives memcont
		# shellcheck disable=SC2086
		ghdl --synth $G --out=verilog -gAWIDTH=24 -gCAWIDTH=9 -gLAWIDTH=8 -gCLKMHZ=80 SDRAMC 2> "$O/$n.gerr" |
			sed 's/^module sdramc\b/module SDRAMC/I' > "$O/$(basename "$d").v"
	fi
	# shellcheck disable=SC2086
	iverilog -g2012 -DX68K_BWIDTH=7 $P -s x68k_sdram_tb -o "$O/$n.vvp" tb/de25/x68k_sdram_tb.sv "$O/$(basename "$d").v" \
		> "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL x68k_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
S=de25/rtl/SDRAMC_a5.vhd
for a in "s1 SEED=1" "s2 SEED=2" "p55 PH=5500" "p85 PH=8500" "p100 PH=10000" "p110 PH=11000"; do
	# shellcheck disable=SC2086
	set -- $a
	run "$1" $S N="$N" "$2"
	grep -v 'finish called' "$O/$1.log"; grep -q '^PASS' "$O/$1.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" $S > "$O/$1.vhd"
	cmp -s $S "$O/$1.vhd" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.vhd" N=3000
	if w=$(grep -m1 -E 'expected|: chip, |start-up:|missing' "$O/$1.log"); then echo "ok   fault $1 ($2): $w"; else echo "FAIL fault $1 ($2) was not seen: $(grep -v 'finish called' "$O/$1.log" | tail -1)"; fail=1; fi
}
fault oe   "write data without its enable"   "s/dq_oe<='1'/dq_oe<='0'/"
fault rfc  "50 ns after a REFRESH"           "s/when 9 =>/when 2 =>/"
fault init "the start-up wait of the DE10"   "s/INITTIMERCNT : integer :=16000/INITTIMERCNT : integer :=1000/"
fault mask "byte enables ignored"            's/(not we)/"00"/;s/<=not we;/<="00";/'
fault cas  "CL3 asked for"                   's/0000000100111/0000000110111/'
[ $fail = 0 ] && echo "PASSED: x68k_sdram" || { echo "FAILED: x68k_sdram"; exit 1; }
