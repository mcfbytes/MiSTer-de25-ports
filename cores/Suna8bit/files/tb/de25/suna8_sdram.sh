#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# suna8_media_sdram in its DE25 form against a strict chip model, in lockstep with its DE10 text (suna8_sdram_tb.sv); a
# sweep of the SDRAM clock's phase over the way out and back; then planted faults that must each fail.
# usage: tb/de25/suna8_sdram.sh [CLOCKS]   (default 200000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-200000}
O=${DE25_TB_OUT:-tb/out/de25}/suna8_sdram
mkdir -p "$O"
F="rtl/suna8_media_sdram.sv"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" "$F"
iverilog -E -g2012 -o "$O/de10.p" "$F"
sed -E 's/\b(suna8_media_sdram|suna8_sdram_controller)\b/\1_de10/' "$O/de10.p" > "$O/de10.sv"
# the Cyclone V DDIO cell as the DE10 text uses it: the clock turned over
cat > "$O/ddio.v" <<'EOF'
`timescale 1ps/1ps
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="",
	oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
EOF
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Psuna8_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s suna8_sdram_tb -o "$O/$n.vvp" rtl/suna8_media_pkg.sv tb/de25/suna8_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/suna8_sdram_tb.sv "$O/ddio.v" sys/de25/de25_sdram_clk.sv > "$O/$n.err" 2>&1 ||
		{ head -20 "$O/$n.err"; echo "FAIL suna8_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
# the phase the build uses, at the ends and the middle of the board's way out and back
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
for r in 3900 6500 9100; do
	run "r$r" "$O/de25.sv" N="$N" SEED="$r" PH="$PH" R="$r"
	cat "$O/r$r.log"; grep -q '^PASS' "$O/r$r.log" || fail=1
done
sweep() {   # RETURN: the phases that pass, in ns
	w=
	for ph in $(seq 0 31); do
		run "sw$1" "$O/de25.sv" N=3000 IMG=256 PH=$((ph * 1000)) R="$1"
		if grep -q '^PASS' "$O/sw$1.log"; then w="$w $ph"; fi
	done
	echo "$w " > "$O/sweep$1"
}
for r in 3900 9100; do echo "not finished" > "$O/sweep$r"; done
sweep 3900 & q=$!
sweep 9100
wait $q || fail=1
for r in 3900 9100; do
	w=$(cat "$O/sweep$r")
	echo "sweep, return $r ps, phases that pass (ns):$w"
	case "$w " in *" $(seq -s " " 2 21) "*) ;; *) echo "FAIL suna8_sdram: 2 to 21 ns is not all inside the window"; fail=1 ;; esac
done
run base "$O/de25.sv" N=5000 IMG=512 PH="$PH"
grep -q '^PASS' "$O/base.log" || { echo "FAIL base"; cat "$O/base.log"; fail=1; }
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=5000 IMG=512 PH="$PH"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault direct "the DE10's sample, a clock later"  's/<= dq_in;/<= SDRAM_DQ;/'
fault init   "two refreshes at the start"        "s/init_refresh == 3'd6/init_refresh == 3'd0/"
fault refi   "a refresh every 8.3 us"            's/REFRESH_CYCLES = 160/REFRESH_CYCLES = 200/'
fault trfc   "one clock less after a REFRESH"    's/ST_REFRESH_WAIT1: state <= ST_REFRESH_WAIT2;/ST_REFRESH_WAIT1: begin busy <= 0; state <= ST_IDLE; end/'
fault cl     "CL3 in the mode register"          "s/3'd2, 1'b0, 3'b000/3'd3, 1'b0, 3'b000/"
fault fifo   "no way round the FIFO's RAM"       "s/fifo_new   <= .*/fifo_new <= 1'b0;/"
fault head   "the FIFO's head not read ahead"    "s/media_wr_fifo_pop \? 1'b1 : 1'b0/1'b0/"
[ $fail = 0 ] && echo "suna8_sdram: PASS" || { echo "suna8_sdram: FAIL"; exit 1; }
