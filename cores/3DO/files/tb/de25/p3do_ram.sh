#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The 3DO core's RAM forms and its divider (de25/rtl/p3do_{ram,vram,math}_a5.sv) against models of the DE10's
# megafunctions (p3do_ram_tb.sv). Then each planted fault must fail.
# usage: tb/de25/p3do_ram.sh [CLOCKS]   needs verilator 5; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-200000}
O=$(mktemp -d "${TMPDIR:-/tmp}/p3do_ram.XXXXXX"); trap 'rm -rf "$O"' EXIT
run() {   # NAME DIR CLOCKS
	verilator --binary --timing --assert -Wno-fatal -Wno-lint -GN="$3" --top-module p3do_ram_tb --Mdir "$O/$1" -o sim \
		tb/de25/p3do_ram_tb.sv "$2/p3do_ram_a5.sv" "$2/p3do_vram_a5.sv" "$2/p3do_math_a5.sv" > "$O/$1.log" 2>&1 ||
		{ tail -30 "$O/$1.log"; echo "FAIL p3do_ram: $1 does not compile"; exit 1; }
	"$O/$1/sim" > "$O/$1.out" 2>&1 || true
}
fail=0
run base de25/rtl "$N"; grep '^PASS\|^FAIL' "$O/base.out" | tail -5; grep -q '^PASS' "$O/base.out" || fail=1
fault() {   # NAME WHAT SED
	mkdir -p "$O/src_$1"; cp de25/rtl/p3do_*_a5.sv "$O/src_$1/"; sed -i "$3" "$O/src_$1"/*.sv
	cat "$O/src_$1"/*.sv | cmp -s - "$O/all.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/src_$1" 40000
	m=$(grep -m1 '^FAIL' "$O/$1.out" | cut -c1-110 || true)
	if [ -z "$m" ] || grep -q '^PASS' "$O/$1.out"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2): $m"; fi
}
cat de25/rtl/p3do_*_a5.sv > "$O/all.sv"
fault byp    "no bypass of a row written at the read edge" "s/byp ? byp_d : qa/1'b0 ? byp_d : qa/"
fault merge  "a packed byte write clears its neighbour"    "s/WREN\[1\] ? DATA\[15:8\] : old\[15:8\]/DATA[15:8]/"
fault second "port A writes at both edges' addresses"      "s/wire second = ~(t ^ t_s);/wire second = (t ^ t_s);/"
fault hit    "a clear trusts the word on the output"       "s/wire          hit  = (la == w1);/wire          hit  = 1'b1;/"
fault rem    "the quotient truncates towards zero"         "s/wire up  = n_neg/wire up  = 1'b0/"
fault row    "a row of 32 words never written"             "s/wraddress\[widthad-1:5\] == r)/wraddress[widthad-1:5] == r \&\& r != 3)/"
fault lane   "the byte enables are not used"               "s/wire we = wren & byteena\[k\];/wire we = wren;/"
[ $fail = 0 ] && echo "p3do_ram: PASS" || { echo "p3do_ram: FAIL"; exit 1; }
