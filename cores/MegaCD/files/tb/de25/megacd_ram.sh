#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/mcd_ram_a5.vhd and .sv against Intel's altsyncram (megacd_ram_tb.sv), then with the array's answer
# to a read of the word written in that clock made X (MCD_A5_RDW_X), then with planted faults.
# usage: tb/de25/megacd_ram.sh ALTERA_MF_V [CLOCKS]   (Quartus's altera_mf.v; not in this repository: Intel's licence)
# Needs ghdl >= 4 and iverilog >= 12 on PATH.
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/megacd_ram.sh ALTERA_MF_V [CLOCKS]}; N=${2:-20000}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/megacd_ram.XXXXXX"); trap 'rm -rf "$O"' EXIT
F="--std=08 -frelaxed -Wno-hide -Wno-binding --workdir=$O"
# shellcheck disable=SC2086
ghdl -a $F de25/rtl/mcd_ram_a5.vhd
: > "$O/nl.v"
for s in 9_8_9_8 9_7_9_7 6_7_6_7 6_35_6_35 6_9_6_9 5_11_5_11 7_8_7_8 14_8_14_8 13_8_13_8 16_8_16_8 14_8_13_16 13_8_12_16 9_8_8_16; do
	IFS=_ read -r a b c d <<-S
		$s
	S
	# shellcheck disable=SC2086
	ghdl --synth $F --out=verilog -gaddr_width_a=$a -gdata_width_a=$b -gaddr_width_b=$c -gdata_width_b=$d dpram_dif 2>/dev/null |
		sed "s/^module dpram_dif\>/module d_$s/" >> "$O/nl.v"
done
# shellcheck disable=SC2086
ghdl --synth $F --out=verilog -gaddr_width=16 -gdata_width=16 spram 2>/dev/null | sed 's/^module spram\>/module spram_16_16/' >> "$O/nl.v"
# shellcheck disable=SC2086
ghdl --synth $F --out=verilog obj_cache > "$O/oc.v" 2>/dev/null
[ "$(grep -c '^module d_\|^module spram_16_16' "$O/nl.v")" = 14 ] || { echo "FAILED megacd_ram: netlists"; exit 1; }

bench() { # NAME SV DEFINES
	iverilog -g2012 $3 -Pmegacd_ram_tb.N=$N -s megacd_ram_tb -o "$O/$1.vvp" tb/de25/megacd_ram_tb.sv "$2" "$O/nl.v" "$O/oc.v" "$mf" \
		> "$O/$1.err" 2>&1 || { grep -m5 error "$O/$1.err"; echo "FAILED megacd_ram: $1 does not compile"; exit 1; }
	vvp -n "$O/$1.vvp" | grep '^PASS\|^FAIL' > "$O/$1.log" || true
}
r=0
S=de25/rtl/mcd_ram_a5.sv
for v in "" -DMCD_A5_RDW_X; do bench "a$v" $S "$v"; sed "s/^/[${v:-plain}] /" "$O/a$v.log"; grep -q ^PASS "$O/a$v.log" || r=1; done
N=3000
n=0
while IFS='|' read -r name e; do
	n=$((n + 1)); sed "$e" $S > "$O/f$n.sv"
	if cmp -s $S "$O/f$n.sv"; then echo "FAIL fault $name: nothing planted"; r=1; continue; fi
	bench "f$n" "$O/f$n.sv" ""
	if grep -q ^PASS "$O/f$n.log"; then echo "FAIL fault $name: not caught"; r=1; else echo "ok   fault $name caught"; fi
done <<'F'
sp_new_data|s/assign q = new_q ? d_q : q_raw;/assign q = q_raw;/
no_forward_a|s/else if (pa_we \&\& pa_addr == addr_a)     fa <= pa_d;/else if (1'b0) fa <= pa_d;/
no_forward_b_to_a|s/else if (pb_we \&\& pb_addr == addr_a)     fa <= pb_d;/else if (1'b0) fa <= pb_d;/
cross_new|s/else if (pb_we \&\& pb_addr == addr_a)     fa <= pb_d;/else if (we_b \&\& addr_b == addr_a) fa <= d_b;/
lane_swap|s/we_a \&\& lane == k/we_a \&\& lane != k/
lane_late|s/assign q_a = qa_lanes\[lane_q\*NDW/assign q_a = qa_lanes[lane*NDW/
F
[ $r = 0 ] && echo "PASS megacd_ram.sh" || { echo "FAILED megacd_ram.sh"; exit 1; }
