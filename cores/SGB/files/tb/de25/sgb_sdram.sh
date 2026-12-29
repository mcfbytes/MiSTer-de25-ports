#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv beside rtl/sdram.sv's DE10 text on a strict chip model (sgb_sdram_tb.sv), over the SNES cycle
# lengths, the Game Boy speeds, both clock sets and the SDRAM_CLK phases; then each planted fault must fail.
# usage: tb/de25/sgb_sdram.sh [quick|faults]   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/sgb_sdram
command -v iverilog >/dev/null 2>&1 || { echo "tb/de25/sgb_sdram.sh: needs Icarus Verilog (iverilog, vvp)" >&2; exit 2; }
mkdir -p "$O"
# the DE10 text in the form Icarus takes: declarations above their use, the DQ register apart from its pin, 3-bit states
cat > "$O/de10.sed" <<'E'
s/^module sdram$/module sdram_de10/
s/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/
s/^assign SDRAM_nCS = 0;/reg [15:0] dqr; assign SDRAM_DQ = dqr; initial SDRAM_nCS = 0;/
s/^localparam STATE_/localparam [2:0] STATE_/
/^localparam MODE_[NRLP][A-Z]* *= 2/d
/^reg \[1:0\] mode;/d
/^reg \[4:0\] reset=/d
s/^reg  \[2:0\] state;/localparam MODE_NORMAL=2'b00, MODE_RESET=2'b01, MODE_LDM=2'b10, MODE_PRE=2'b11; reg [1:0] mode=0; reg [4:0] reset=5'h1f; reg [2:0] state=0;/
/^	reg \[24:1\] last_a\[3\]/d
s/^\/\/ access manager/reg [24:1] last_a[0:2]; initial begin last_a[0]='1; last_a[1]='1; last_a[2]='1; end/
s/^	reg init_old=0;/	static reg init_old=0;/
s/^	SDRAM_DQ <= .Z;/	dqr <= 16'hzzzz;/
s/SDRAM_nWE, SDRAM_DQ} <=/SDRAM_nWE, dqr} <=/
E
sed -f "$O/de10.sed" rtl/sdram.sv > "$O/de10.sv"
cat >> "$O/de10.sv" <<'V'
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="",
	oe_reg="", power_up_high="", width=1) (input datain_h, datain_l, outclock, output dataout,
	input aclr, aset, oe, outclocken, sclr, sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule
V
fails=0
arm() { # NAME CONTROLLER PARAMS...
	n=$1 c=$2; shift 2; P=""
	for p in "$@"; do P="$P -Psgb_sdram_tb.$p"; done
	: > "$O/$n.log"
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s sgb_sdram_tb -o "$O/sim.vvp" tb/de25/sgb_sdram_tb.sv tb/de25/sgb_sdram_model.sv "$O/de10.sv" "$c" \
		sys/de25/de25_sdram_clk.sv > "$O/$n.cc" 2>&1 || { cat "$O/$n.cc"; return 1; }
	vvp -n "$O/sim.vvp" > "$O/$n.log" 2>&1 </dev/null || :
	grep -q '^PASS' "$O/$n.log"
}
S=de25/rtl/sdram_a5.sv
run() { if arm "$@"; then echo "ok   $1: $(grep 'wrong where' "$O/$1.log")"; else echo "FAIL $1"; tail -14 "$O/$1.log"; fails=$((fails + 1)); fi; }
if [ "${1:-}" = quick ] || [ "${1:-}" = faults ]; then
	run l0_g4 $S N=6000
else
	for l in 6 8 0; do for g in 4 5 0; do run "l${l}_g$g" $S LEN=$l GB=$g "SEED=$((l * 10 + g + 1))"; done; done
	run g7 $S GB=7 N=10000; run g9 $S GB=9 N=10000
	run noslip $S SLIP=1000000 LEN=8 N=10000
	for p in 5820 7275; do run "ph$p" $S PH=$p N=10000; done
	run pal $S T=11746 PH=6836 N=20000
	run pal_g5 $S T=11746 PH=6836 GB=5 LEN=6 N=20000
fi
sed -n '/OAM DMA/p;/^DE25: /p;/^model/p' "$O/l0_g4.log"
# planted faults: each edit must match and the bench must fail
nf=0
[ "${1:-}" = quick ] ||
while IFS='|' read -r name expr; do
	case $name in ''|'#'*) continue;; esac
	nf=$((nf + 1))
	sed "$expr" $S > "$O/f_$name.sv"
	if cmp -s $S "$O/f_$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; fi
	if arm "fault_$name" "$O/f_$name.sv" N=6000; then echo "FAIL fault $name: not caught"; fails=$((fails + 1)); else echo "ok   fault $name: caught"; fi
done <<'F'
trcd_1|s/if (x2) begin/if (x1) begin/
same_bank_4|s/wire same_ok = ready \& (rage == 3'd7) \& (age == 3'd7)/wire same_ok = ready \& (rage == 3'd7) \& (age >= 3'd4)/
trfc_4|s/(rage == 3'd7)/(rage >= 3'd4)/
tac_late|s/f1 <= {f1\[2:0\], x2 \& ~cwe \&  cch}/f1 <= {f1[2:0], x1 \& ~cwe \&  cch}/
wrong_lane|s/a1\[0\] ? ld1\[15:8\] : ld1\[7:0\]/ld1[7:0]/
no_refresh|s/assign go_ref = dec/assign go_ref = 1'b0 \& dec/
held_strobe|s/(~o_rd1 . (ch1_addr != a1))/(~o_rd1)/
capture_early|s/if (f1\[3\]) ld1 <= dq_in/if (f1[2]) ld1 <= dq_in/
stale_ch1|s/if (ch0_wr) v1 <= 1'b0/if (ch0_wr) v1 <= v1/
stale_ch0|s/v0  <= ~ch0_wr;/v0  <= 1'b1;/
F
[ $fails -eq 0 ] && echo "PASSED: sgb_sdram, $nf planted faults caught" || { echo "FAILED: sgb_sdram ($fails)"; exit 1; }
