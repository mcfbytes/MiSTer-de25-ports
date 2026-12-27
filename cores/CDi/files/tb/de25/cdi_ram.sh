#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/cdi_ram_a5.sv's RAMs against plain arrays with the DE10's behaviour (cdi_ram_tb.sv), with the inferred arrays
# as Icarus reads them and with X for a read of the word written in that clock; then planted faults, each of which must
# fail. usage: tb/de25/cdi_ram.sh   needs iverilog 12; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/cdi_ram; mkdir -p "$O"
R=de25/rtl/cdi_ram_a5.sv
# X on a same-clock collision, in the bench's copy alone
sed -e 's/qa_raw <= mem\[addr_a\];/qa_raw <= ((pa_lands \&\& pa_addr == addr_a) || (pb_we \&\& pb_addr == addr_a)) ? {DW{1'"'"'bx}} : mem[addr_a];/' \
	-e 's/qb_raw <= mem\[addr_b\];/qb_raw <= ((pa_lands \&\& pa_addr == addr_b) || (pb_we \&\& pb_addr == addr_b)) ? {DW{1'"'"'bx}} : mem[addr_b];/' \
	-e 's/q_raw <= mem\[raddr\];/q_raw <= (p_we \&\& p_addr == raddr) ? {DW{1'"'"'bx}} : mem[raddr];/' $R > "$O/x.sv"
[ "$(diff $R "$O/x.sv" | grep -c '^>')" = 3 ] || { echo "FAIL cdi_ram: the X form did not take"; exit 1; }
# Icarus has no unpacked structs, and the RAMs use none: they are out of its copy of the include file
sed '/^typedef struct {/,/^}/d' rtl/include/videotypes.svh > "$O/videotypes.svh"
[ "$(grep -c '^typedef struct packed' "$O/videotypes.svh")" = 4 ] || { echo "FAIL cdi_ram: videotypes.svh is not as expected"; exit 1; }
run() {   # NAME DUT
	iverilog -g2012 -I"$O" -s cdi_ram_tb -o "$O/$1.vvp" "$2" tb/de25/cdi_ram_tb.sv > "$O/$1.err" 2>&1 ||
		{ cat "$O/$1.err"; echo "FAIL cdi_ram: $1 does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
for a in "plain $R" "x $O/x.sv"; do
	# shellcheck disable=SC2086
	set -- $a; run "$1" "$2"
	echo "$1: $(grep '^PASS\|^FAIL' "$O/$1.log" | tail -1)"; grep -q '^PASS' "$O/$1.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" "$O/x.sv" > "$O/$1.sv"
	cmp -s "$O/x.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv"
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2) fails: $(grep -m1 '^FAIL' "$O/$1.log")"; fi
}
fault fwd  "no forwarding to port B"       's/else if (pa_we \&\& pa_addr == addr_b) fb <= pa_d;//'
fault lane "byte enables crossed"          's/we1 \& be1\[i\]/we1 \& be1[3 - i]/'
fault old  "the audio FIFO without its forward" 's/s <= p_we \&\& p_addr == raddr;/s <= 1'"'"'b0;/'
fault sel  "the byte select a clock early" 's/q = word\[{sel, /q = word[{raddr[2:0], /'
[ $fail = 0 ] && echo "cdi_ram: PASS" || { echo "cdi_ram: FAIL"; exit 1; }
