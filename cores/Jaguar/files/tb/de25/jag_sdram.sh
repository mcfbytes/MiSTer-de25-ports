#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/jag_sdram.sv against a strict chip model (jag_sdram_tb.sv, jag_sdram_model.sv: IS42VM16320G-6 figures in ns,
# read data valid from tAC to tOH only, 4.8 ns of board delay): start-up, console traffic, cartridge, download, resets.
# Then the edges of SDRAM_CLK's phase in this model at three board delays, and planted faults, each of which must fail.
# usage: tb/de25/jag_sdram.sh [CLOCKS]   (default 1000000 for the main run)   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
N=${1:-1000000}
O=${DE25_TB_OUT:-tb/out/de25}/jag_sdram; mkdir -p "$O"
run() {   # NAME CONTROLLER PARAMS...
	n=$1 c=$2; shift 2; P=""; for p in "$@"; do P="$P -Pjag_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s jag_sdram_tb -o "$O/$n.vvp" tb/de25/jag_sdram_tb.sv tb/de25/jag_sdram_model.sv "$c" sys/de25/de25_sdram_clk.sv
	vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 < /dev/null || true
	grep -q '^PASS$' "$O/$n.log"
}
fail=0
if run main de25/rtl/jag_sdram.sv "N=$N"; then grep -v '^PASS\|finish' "$O/main.log"; else cat "$O/main.log"; echo "FAIL main"; fail=1; fi
run gap8 de25/rtl/jag_sdram.sv N=100000 GAP=8 && echo "ok   8 clocks a download word" || { echo "FAIL gap8"; fail=1; }
run hot de25/rtl/jag_sdram.sv N=60000 HOT=1 && echo "ok   commands closer than the console's: held back, right" || { echo "FAIL hot"; fail=1; }
PH=$(sed 's/.*@\([0-9]*\)ps.*/\1/' de25/core_mhz)
for xr in 4000 4800 5500; do
	ok=""; for ph in 1500 2000 2500 3000 3500 "$PH" 4500 5000 5500 6000 6500 7000; do run "ph$ph" de25/rtl/jag_sdram.sv N=60000 XR=$xr PH="$ph" && ok="$ok $ph"; done
	echo "phases that pass in the model with $xr ps of board delay:$ok"
	case " $ok " in *" 3000 3500 $PH 4500 5000 "*) ;; *) echo "FAIL the phase of de25/core_mhz ($PH) has less than 1 ns on a side"; fail=1;; esac
done
fault() {  # NAME SED-EXPRESSION
	sed "$2" de25/rtl/jag_sdram.sv > "$O/f_$1.sv"
	cmp -s "$O/f_$1.sv" de25/rtl/jag_sdram.sv && { echo "FAIL fault $1 changes nothing"; fail=1; return; }
	if run "f_$1" "$O/f_$1.sv" N=100000 HOT=1; then echo "FAIL fault $1 not seen"; fail=1; else
		echo "ok   fault $1: $(grep '^FAIL' "$O/f_$1.log" | head -1)"; fi
}
fault trcd 's/^\t\tS_C1: state <= S_C2;/\t\tS_C1: begin command <= CMD_READ; SDRAM_BA <= r_ba; SDRAM_A <= r_col; state <= S_C2; end/'
fault tras 's/^\t\tS_C4: state <= S_C5;/\t\tS_C4: begin command <= CMD_PRECHARGE; SDRAM_BA <= r_ba; state <= S_C5; end/'
fault trfc 's/S_RF8 = 24/S_RF8 = 23/'
fault forward 's/rd1\[0\] ? dq_reg : dout_r\[47:32\]/dout_r[47:32]/'
fault dqm 's/SDRAM_A  <= 0;     \/\/ DQM.*/SDRAM_A <= {2'"'"'b11, 11'"'"'d0};/'
fault ref_open 's/(refresh_due || do_ref) \&\& !row_open/(refresh_due || do_ref)/'
fault turn 's/if (n_rd == 0) begin/if (1) begin/'
fault trp2 's/else if (c2_q \&\& !n_c2)/else if (c2_q)/'
fault n_act 's/if (n_act == 0 \&\& !n_wr) begin/if (1) begin/'
fault ref7 's/count <= T_REF8/count < T_REF8/'
fault start152 "s/START      = 14'd11000/START      = 14'd16000/"
fault loader 's/if (ch2_req) ch2_ready <= 0;/if (state == S_C2) ch2_ready <= 0;/'
[ $fail = 0 ] && echo "jag_sdram: PASS" || { echo "jag_sdram: FAIL"; exit 1; }
