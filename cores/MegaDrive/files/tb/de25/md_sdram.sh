#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict chip model and, in lockstep, upstream's rtl/sdram.sv (tb/de25/md_sdram_tb.sv): both
# TV rates at the phases built (de25/core_up, de25/vid_mhz), the SVP fetching or not, two pairs of delays (DC: command
# against clock; DI: clock out, chip to FPGA and in): the first as the Minimig port's fit reports these pins, one longer.
# `sweep` prints the working phases for four pairs. Each planted fault must fail.
# usage: tb/de25/md_sdram.sh [sweep]   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), MD_BASE
set -eu
cd "$(dirname "$0")/../.."
BASE=${MD_BASE:-c6efd16}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/md_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
# upstream's controller for Icarus: another module name, SDRAM_DQ through a register and a wire, its registers static and
# from 0, the names of its init declared before their use, no altddio_out, its states and modes with their sizes (Icarus
# takes an unsized localparam in a casex label for a wider one)
git show "$BASE:rtl/sdram.sv" | awk '
	/^localparam MODE_(NORMAL|RESET|LDM|PRE) |^reg \[1:0\] mode;|^reg \[4:0\] reset=/ { d = d $0 "\n"; next } { t = t $0 "\n" }
	END { i = index(t, "\nreg  [2:0] state;"); printf "%s\n%s%s", substr(t, 1, i), d, substr(t, i) }' |
	sed -e 's/^module sdram$/module sdram_de10/' -e 's/inout  reg \[15:0\] SDRAM_DQ/inout  wire [15:0] SDRAM_DQ/' \
	-e "s/^\(\s*\)SDRAM_DQ <= 'Z/\1dq_r <= 'Z/" -e 's/SDRAM_nWE, SDRAM_DQ} <= {CMD_WRITE/SDRAM_nWE, dq_r} <= {CMD_WRITE/' \
	-e 's/^reg  \[2:0\] state;/reg [15:0] dq_r; assign SDRAM_DQ = dq_r;\nreg  [2:0] state = 0;/' -e 's/^reg \[1:0\] mode;/reg [1:0] mode = 0;/' \
	-e 's/reg \[9:0\] rfs_cnt;/static reg [9:0] rfs_cnt = 0;/' -e 's/reg rfs, rfs2;/static reg rfs = 0, rfs2 = 0;/' \
	-e 's/output reg        ack\([012]\)/output reg        ack\1 = 0/' -e 's/reg init_old=0;/static reg init_old=0;/' -e '/^altddio_out/,/^);/d' \
	-e 's/^localparam STATE_/localparam [2:0] STATE_/' -e 's/^localparam MODE_/localparam [1:0] MODE_/' > "$out/ref.sv"
[ "$(grep -c dq_r "$out/ref.sv")" = 3 ] && [ "$(grep -c static "$out/ref.sv")" = 3 ] || { echo "FAIL: upstream's sdram.sv is not what the edits expect"; exit 1; }
one() { # NAME DUT PARAMETERS
	run "iverilog -g2012 -s md_sdram_tb -o $out/$1.vvp $3 tb/de25/md_sdram_tb.sv tb/de25/md_sdram_model.sv sys/de25/de25_sdram_clk.sv $2 $out/ref.sv && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
p() { a=; for x in $1; do a="$a -P md_sdram_tb.$x"; done; echo "$a"; }
D=de25/rtl/sdram_a5.sv
if [ "${1:-}" = sweep ]; then
	for t in 9312 9398; do for d in "DC=0 DI=2400" "DC=0 DI=3000" "DC=1200 DI=4000" "DC=2300 DI=6500"; do
		ok=
		for ph in 1500 2000 2500 3000 3500 4000 4500 5000 5500 6000 6500 7000 7500 8000 8500; do
			one sw "$D" "$(p "T=$t P=$ph N=200 NDL=100 PARKS=0 SVP=0 $d")" && ok="$ok $ph" || :
		done
		echo "T $t, $d: phases that pass:${ok:- none}"
	done; done
	exit 0
fi
phase() { grep -o '@[0-9]*ps' "$1" | tr -dc 0-9; }
PP=$(phase de25/core_up); PN=$(phase de25/vid_mhz); fail=0; n=0
for sv in 1 0; do for d in "DC=0 DI=2400" "DC=1500 DI=5500"; do for tp in "9312 $PN" "9398 $PP"; do
	set -- $tp; n=$((n + 1))
	echo "-- T $1 ps, phase $2 ps, $d, SVP $sv"
	one r "$D" "$(p "T=$1 P=$2 SEED=$n SVP=$sv $d")" || fail=1
	grep -v "finish\|warning: Static" "$out/r.log" | tail -20
done; done; done
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" "$D" > "$out/f$f.sv"
	if cmp -s "$D" "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "$(p "T=9312 P=$PN N=2500")"; then echo "FAIL fault $name: not caught"; fail=1
	else ! grep -q '^BENCH' "$out/f.log" && grep -q '^FAIL\|^CHIP' "$out/f.log" && echo "ok   fault $name: $(grep -m1 '^CHIP\|^FAIL' "$out/f.log")" || { echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; }; fi
done <<'F'
cl2_mode|s/00_011_0_000/00_010_0_000/
trcd_1|s/ST_RW   = 4'd2/ST_RW   = 4'd1/
tras_short|s/ST_PRE  = 4'd5/ST_PRE  = 4'd4/
trfc_short|s/ST_REF  = 4'd8/ST_REF  = 4'd7/
refresh_rare|s/REF_LATE  = 812/REF_LATE  = 900/;s/REF_SOON  = 640/REF_SOON  = 880/
refresh_often|s/REF_SOON  = 640/REF_SOON  = 300/
refresh_first|s/late & ~(p1 & run)/late/;s/ref_now <= soon & rq\[1\]/ref_now <= 1'b0/
init_wait|s/>= INIT_WAIT\[15:0\]/>= 16'd100/
no_init_refresh|s/ip\[7:4\] <= 4'd8/ip[7:4] <= 4'd0/
write_late|s/dq_oe <= act & we & (st == ST_RW)/dq_oe <= act \& we \& (st == ST_RW + 1)/
old_word|s/wire \[15:0\] dout = fresh ? dq_i : hold/wire [15:0] dout = hold/
no_hold|s/wire \[15:0\] dout = fresh ? dq_i : hold/wire [15:0] dout = dq_i/
park_open|s/parked <= idle & qu_s\[1\]/parked <= qu_s[1]/
park_refresh|s/wire take_rf = idle & ~parked/wire take_rf = idle/;s/{rc, soon, late} <= 12'd0;//
no_makeup|s/owed <= 4'd8/owed <= 4'd0/
byte_mask|s/st == ST_RW) ? dqm : 2'b00/st == ST_RW) ? 2'b00 : 2'b00/
F
[ $fail = 0 ] && echo "PASSED: md_sdram, $n runs, $f planted faults caught" || { echo "FAILED: md_sdram"; exit 1; }
