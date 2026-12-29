#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/sdram_a5.sv against a strict chip model and against rtl/sdram.sv's DE10 text (megacd_sdram_tb.sv).
# usage: tb/de25/megacd_sdram.sh [ACCESSES]   (default 20000 per port and arm; one run at a time)
# Runs iverilog on the host, or in the image DE25_TB_IMAGE (default de25-tb-iv:local) when there is none.
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/megacd_sdram.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "$O"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$O:$O" -w "$PWD" \
		"${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}

# the DE10 text as Icarus takes it: the DQ register behind an assign, its clock as altddio_out makes it, power-up zeros
tr -d "\r" < rtl/sdram.sv | sed -e 's/^module sdram$/module sdram_de10/' -e 's/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/' \
	-e "s/^\tSDRAM_DQ <= 'Z;/\tdq_r <= 16'hZZZZ;/" -e 's/SDRAM_nWE, SDRAM_DQ} <=/SDRAM_nWE, dq_r} <=/' \
	-e 's/^reg  \[2:0\] state;/reg [2:0] state = 0; reg [1:0] mode = 0; reg [4:0] reset = 5'"'"'h1f; reg [15:0] dq_r; assign SDRAM_DQ = dq_r;/' \
	-e '/^reg \[1:0\] mode;/d' -e '/^reg \[4:0\] reset=/d' -e 's/old_rd, old_wr;/old_rd = 0, old_wr = 0;/' \
	-e 's/^\treg \([^;]*\)=\(.*\);/\tstatic reg \1=\2;/' -e 's/^\t\treg init_old=0/\t\tstatic reg init_old=0/' \
	-e 's/^localparam STATE_/localparam [2:0] STATE_/' -e '/^localparam MODE_/d' -e "s/^\/\/ access manager/localparam [1:0] MODE_NORMAL = 0, MODE_RESET = 1, MODE_LDM = 2, MODE_PRE = 3;/" \
	-e 's/^\(\t*\)endcase;/\1endcase/' -e '/^altddio_out/,/^);/d' > "$O/a.sv"
sed -i 's/^endmodule/assign SDRAM_CLK = ~clk;\nendmodule/' "$O/a.sv"
grep -q 'dq_r <= 16' "$O/a.sv" && grep -q 'dq_r} <=' "$O/a.sv" && grep -q '^module sdram_de10' "$O/a.sv" ||
	{ echo "FAIL megacd_sdram: rtl/sdram.sv is not in the form expected"; exit 1; }

fails=0
# arm NAME WANT(PASS|FAIL) SOURCE DEFINES PARAMS...
arm() {
	n=$1 want=$2 src=$3 defs=$4; shift 4
	P=""; for p in "$@"; do P="$P -Pmegacd_sdram_tb.$p"; done
	run "iverilog -g2012 $defs $P -s megacd_sdram_tb -o $O/$n.vvp tb/de25/megacd_sdram_tb.sv tb/de25/megacd_sdram_model.sv \
		$O/a.sv $src sys/de25/de25_sdram_clk.sv > $O/$n.cl 2>&1; vvp -n $O/$n.vvp > $O/$n.log 2>&1" || true
	if grep -q '^PASS' "$O/$n.log" 2>/dev/null; then got=PASS; else got=FAIL; fi
	grep -q '^port B0' "$O/$n.log" 2>/dev/null || { got=NONE; tail -n 5 "$O/$n.cl" "$O/$n.log" 2>/dev/null || true; }
	[ "$got" = "$want" ] && r=ok || { r=FAIL; fails=$((fails + 1)); }
	echo "$r $n: $got, expected $want"
	if [ "$want" = PASS ]; then grep '^port\|^hist\|^model B\|^refresh\|^quiesce\|^FAIL' "$O/$n.log" | sed 's/^/     /'
	else grep '^FAIL' "$O/$n.log" | sort -u | head -4 | sed 's/^/     /'; fi
}
S=de25/rtl/sdram_a5.sv
arm ntsc PASS $S ""            T=9312 P=5291 "N=$N" SEED=1 SLACK=2
arm pal  PASS $S -DSMALL_INIT  T=9398 P=5306 "N=$N" SEED=2 SLACK=2
arm busy PASS $S -DSMALL_INIT  T=9312 P=5291 "N=$N" SEED=3 T0MIN=4 T0VAR=6 T1MIN=4 T1VAR=6 SLACK=2
arm cpu0 PASS $S -DSMALL_INIT  T=9312 P=5291 "N=$N" SEED=4 T0MIN=10 T0VAR=10 ON1=0
arm save PASS $S -DSMALL_INIT  T=9312 P=5291 "N=$N" SEED=5 ON2=1 SLACK=2
arm early PASS $S -DSMALL_INIT T=9312 P=4400 "N=$N" SEED=6 SLACK=2
arm late  PASS $S -DSMALL_INIT T=9312 P=7000 X=4000 "N=$N" SEED=7 SLACK=2
arm quiet PASS $S -DSMALL_INIT T=9312 P=5291 "N=$N" SEED=8 QUIET=1

# planted faults: each must be caught
fault() { n=$1 e=$2; shift 2; sed "$e" $S > "$O/$n.sv"; cmp -s "$O/$n.sv" $S && { echo "FAIL $n: nothing planted"; fails=$((fails + 1)); return; }
	arm "$n" FAIL "$O/$n.sv" -DSMALL_INIT T=9312 P=5291 N=3000 SEED=9 "$@"; }
fault f_trcd  "s/ST_COL = 4'd2/ST_COL = 4'd1/"
fault f_tras  "s/ST_PRE = 4'd5/ST_PRE = 4'd4/"
fault f_trp   "s/ST_PRE = 4'd5/ST_PRE = 4'd6/"
fault f_nopre 's/^.*state == ST_PRE) cmd <= CMD_PRECHARGE;$//'
fault f_auto  "s/{dqm, 2'b00, col}/{dqm, 2'b10, col}/"
fault f_trfc  "s/ST_RLAST = 4'd8/ST_RLAST = 4'd6/"
fault f_cl2   "s/2'b00, 3'd3, 1'b0/2'b00, 3'd2, 1'b0/"
fault f_mask  's/{dqm, 2.b00, col}/{2'"'"'b00, 2'"'"'b00, col}/;s/{SDRAM_DQMH, SDRAM_DQML} <= dqm;//'
fault f_late  "s/ST_LAST = 4'd6/ST_LAST = 4'd7/"
fault f_soon  "s/ST_LAST = 4'd6/ST_LAST = 4'd5/"
fault f_noref "s/wire rfs_ok = .*/wire rfs_ok = 1'b0;/;s/rfs_cnt >= RFS_FORCE/1'b0/"
fault f_oe    "s/^\tdq_oe <= 1'b0;/\tdq_oe <= state == 4'd5;/"
fault f_park  's/if (q_s\[1\]) begin end/if (1'"'"'b0) begin end/' QUIET=1
[ "$fails" -eq 0 ] && echo "PASS megacd_sdram" || { echo "FAILED megacd_sdram: $fails"; exit 1; }
