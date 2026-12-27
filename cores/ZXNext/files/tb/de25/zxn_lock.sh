#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine in both texts, in lockstep (tb/de25/zxn_lock.cpp): upstream's VHDL with its clocks and the DE25's copies with enables
# and its RAMs, on a random program of our own that uses CPU, DMA, copper, sprites, tilemap, Layer 2, LoRes, sound, UART, SPI, CTC.
# usage: tb/de25/zxn_lock.sh [SEEDS [MILLIONS]]   seeds, a list in quotes (default "1 2 3 4 5 6 7 8"), and steps of 56 MHz each (default 40)
#        tb/de25/zxn_lock.sh F [FIRST LAST]       planted faults of tb/de25/zxn_lock_faults.txt, by line; each must print a difference
# env: DE25_TB_OUT (default tb/out/de25), JOBS (default 8). Needs GHDL, verilator 5 and a C++ compiler; 2 GB a build.
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator; do command -v $t >/dev/null || { echo "zxn_lock.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
T=$(mktemp -d "$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/zxn_lock.XXXXXX"); trap 'rm -rf "$T"' EXIT
R=$PWD; J=${JOBS:-8}
netlist() { # DIR new|up
	( cd "$1"; mkdir -p "w$2"; G="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Pw$2 --workdir=w$2"
	# shellcheck disable=SC2046,SC2086
	ghdl -a --std=08 --work=altera_mf "--workdir=w$2" altera_mf.vhd && ghdl -a $G $(cat "$2.f") && ghdl --synth $G --latches --out=verilog zxnext_top > "$2.nl" ) > "$1/$2.err" 2>&1 ||
		{ grep error "$1/$2.err" | head; echo "FAIL GHDL on $1/$2"; return 1; }
	# a netlist is Verilog-2005: names such as `break` are its own
	{ printf '`begin_keywords "1364-2005"\n'; cat "$1/$2.nl"; printf '\n`end_keywords\n'; } > "$1/$2.v"
}
model() { # DIR new|up
	netlist "$1" "$2" || return 1
	rams="tb/de25/zxn_lock_ram.sv"; [ "$2" = up ] || rams="$rams de25/rtl/ram_a5.sv de25/rtl/zxn_mlab_a5.sv"
	# shellcheck disable=SC2086
	verilator --cc -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT --no-timing "-DZXN_MIF=\"$T/keyjoy.bin\"" --output-split 20000 \
		--prefix "V$2" --top-module zxnext_top --Mdir "$1/o$2" $rams "$1/$2.v" > "$1/$2.vl" 2>&1 &&
		make -s -j "$J" -C "$1/o$2" -f "V$2.mk" OPT_FAST=-O2 OPT_SLOW=-O1 "libV$2" > "$1/$2.mk" 2>&1 || { tail -5 "$1/$2.vl"; tail -5 "$1/$2.mk" || :; echo "FAIL Verilator on $1/$2"; return 1; }
}
VR=$(verilator --getenv VERILATOR_ROOT)
link() { # DIR
	c++ -std=c++17 -O2 -I"$1/onew" -I"$T/oup" -I"$VR/include" -I"$VR/include/vltstd" tb/de25/zxn_lock.cpp "$1/onew/libVnew.a" "$T/oup/libVup.a" \
		"$1/onew/libverilated.a" -lpthread -latomic -o "$1/sim" > "$1/link.log" 2>&1 || { tail -5 "$1/link.log"; echo "FAIL link"; return 1; }
}
python3 -I tb/de25/zxn_lock.py text "$T"
model "$T" up; model "$T" new; link "$T"
echo "built both machines"
if [ "${1:-}" = F ]; then
	bad=0; n=0; ran=0; a=${2:-1}; z=${3:-999}
	python3 -I tb/de25/zxn_lock.py prog "$T/p1" 1; python3 -I tb/de25/zxn_lock.py prog "$T/p2" 2
	base=0; for s in 1 2; do "$T/sim" "$T/p$s" $s "${FAULT_M:-20}" > "$T/base$s.log" || { cat "$T/base$s.log"; echo "FAILED: zxn_lock F, the unfaulted machine differs"; exit 1; }; done
	while IFS='|' read -r name file from to; do
		case $name in ''|\#*) continue;; esac
		n=$((n + 1)); [ $n -ge "$a" ] && [ $n -le "$z" ] || continue
		ran=$((ran + 1)); d=$T/f$n; mkdir -p "$d"; hit=
		if python3 -I tb/de25/zxn_lock.py text "$d" "$file" "$from" "$to" && model "$d" new && link "$d"; then
			for s in 1 2; do "$d/sim" "$T/p$s" $s "${FAULT_M:-20}" > "$d/log" 2>&1 || hit=$(grep -m1 '^BAD' "$d/log" || :); [ -z "$hit" ] || break; done
		fi
		if [ -n "$hit" ]; then echo "ok   fault $name: $hit"; else echo "FAIL fault $name: not seen, or did not run"; tail -2 "$d/log" 2>/dev/null || :; bad=1; fi
		rm -rf "$d"
	done < tb/de25/zxn_lock_faults.txt
	[ $bad = 0 ] && [ $ran -gt 0 ] && echo "PASSED: zxn_lock F, $ran planted faults seen" || { echo "FAILED: zxn_lock F"; exit 1; }
	exit 0
fi
seeds=${1:-1 2 3 4 5 6 7 8}
for s in $seeds; do
	python3 -I tb/de25/zxn_lock.py prog "$T/p$s" "$s"
	( "$T/sim" "$T/p$s" "$s" "${2:-40}" > "$T/run$s.log" 2>&1 || echo "FAIL seed $s: exit $?" >> "$T/run$s.log" ) &
done
wait
bad=0
for s in $seeds; do cat "$T/run$s.log"; grep -q '^PASS' "$T/run$s.log" && ! grep -q '^FAIL\|^BAD' "$T/run$s.log" || bad=1; done
[ $bad = 0 ] && echo "PASSED: zxn_lock, seeds $seeds, ${2:-40} million steps each" || { echo "FAILED: zxn_lock"; exit 1; }
