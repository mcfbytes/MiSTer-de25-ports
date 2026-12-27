#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict chip model and in lockstep with rtl/sdram.sv: both regions at the phase the clock
# files give, a phase and round-trip table, and planted faults that must fail. Needs iverilog 12, or DE25_TB_IMAGE.
# usage: tb/de25/a78_sdram.sh [--table]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "a78_sdram.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/a78_sdram.sh "$@"
fi
# rtl/sdram.sv as Quartus reads it, for Icarus: 3-bit states (it widens STATE_IDLE+1'd1), the mode declared before its
# use, a power-up state, and the data pins' register apart from the port; another module name
sed -e 's/^module sdram$/module sdram_ref/' -e 's/^localparam STATE_/localparam [2:0] STATE_/' -e '/^localparam MODE_/d' \
	-e '/^reg \[1:0\] mode;/d' -e "/^reg \[4:0\] reset=5'h1f;/d" -e 's/inout  reg \[15:0\] SDRAM_DQ/inout [15:0] SDRAM_DQ/' \
	-e "s/SDRAM_DQ <= 'Z/dqr <= 'Z/" -e 's/SDRAM_nWE, SDRAM_DQ}/SDRAM_nWE, dqr}/' \
	-e "s/^wire       rd,wr;/wire rd,wr; reg [15:0] dqr; assign SDRAM_DQ = dqr; reg [1:0] mode=1; reg [4:0] reset=5'h1f; localparam [1:0] MODE_NORMAL=0, MODE_RESET=1, MODE_LDM=2, MODE_PRE=3; initial state = 0;/" \
	-e 's/^reg \[15:0\] last_data;/& initial last_data = 0;/' rtl/sdram.sv > "$O/sdram_ref.sv"
mk() { rm -f "$1"; iverilog -g2012 -s tb -o "$1" tb/de25/a78_sdram_tb.sv tb/de25/a78_sdram_chip.sv "$2" "$O/sdram_ref.sv" 2>&1 | grep -v "explicit lifetime\|constant selects" || :; }
mk "$O/a78_sdram.vvp" de25/rtl/sdram_a5.sv
run() { vvp -n "$@" | grep -v '^  chip\|finish'; }
if [ "${1:-}" = --table ]; then
	for T in 17460 17621; do for rt in 0 3000 5000 6500 8000 10000; do
		l="T=$T round trip $rt ps:"
		for P in 7000 8000 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000; do
			if run "$O/a78_sdram.vvp" +T=$T +P=$P +TCO=$((rt*3/5)) +TPD=$((rt*2/5)) +DIV=20 +LN=1 | grep -q '^OK'; then l="$l $P"; else l="$l -"; fi
		done; echo "$l"
	done; done; exit 0
fi
f=0
for T in 17460 17621; do
	for LN in 0 1; do r=$(run "$O/a78_sdram.vvp" +T=$T +P=13000 +LN=$LN); echo "$r"; echo "$r" | grep -q '^OK' || f=1; done
done
plant() { # NAME SED [DIV, a shorter run] [LN, the ARM's lines]: the edited controller must differ and must fail
	sed "$2" de25/rtl/sdram_a5.sv > "$O/sdram_bad.sv"
	if cmp -s "$O/sdram_bad.sv" de25/rtl/sdram_a5.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	mk "$O/a78_sdram_bad.vvp" "$O/sdram_bad.sv"
	if run "$O/a78_sdram_bad.vvp" +DIV=${3:-4} +LN=${4:-0} | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "tRCD of 1 clock" "s/STATE_CONT  = 3'd3/STATE_CONT  = 3'd2/"
plant "no start-up refresh" 's/mode <= MODE_REF/mode <= MODE_RESET/'
plant "start-up wait of 20 us" "s/INIT_WAIT = 14'd11500/INIT_WAIT = 14'd1150/"
plant "refresh outside the slot" 's/(ref_slot & ~old_slot)/1'"'"'b1/' 1
plant "no refresh slot" 's/(ref_slot & ~old_slot)/1'"'"'b0/'
plant "no refresh in a stopped download" 's/ | ref_any | quiet)) begin/ | quiet)) begin/'
plant "a byte lost behind a refresh" 's/wr_kept <= 1;/wr_kept <= 0;/'
plant "a line's bank opened too soon" "s/ln_rp <= 2'd2/ln_rp <= 2'd0/" 4 1
plant "a refresh while a line is open" 's/ && ref_ok && ((ref_slot/ \&\& ((ref_slot/' 4 1
plant "lines that never let a refresh in" 's/(quiet || ref_any || ref_late)/1'"'"'b0/' 1 1
plant "a line's READ on top of the console's" 's/ln_act \&\& !ln_open \&\& !ch0_cmd/ln_act \&\& !ln_open/' 4 1
plant "a write with one copy" 's/(state == 3.d5 || state == 3.d6)/(state == 3'"'"'d5)/' 4 1
plant "read data taken a clock early" "s/STATE_READY = 3'd6/STATE_READY = 3'd5/"
[ $f = 0 ] && echo "PASSED: a78_sdram" || { echo "FAILED: a78_sdram"; exit 1; }
