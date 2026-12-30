#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv in its DE25 form against a strict chip model, beside its DE10 text (mcr3_sdram_tb.sv); sweeps of the SDRAM
# clock's and the capture clock's phase at five sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/mcr3_sdram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mcr3_sdram
mkdir -p "$O"
tr -d '\r' < rtl/sdram.sv > "$O/src.sv"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" "$O/src.sv"
iverilog -E -g2012 -o "$O/de10.sv" "$O/src.sv"
# Both: registers start at 0, as in the device. The DE10 copy: no altddio_out and no inout reg in Icarus; its clock is the bench's
python3 -I - "$O/de25.sv" "$O/de10.sv" <<'PY'
import re, sys
ZERO = '''initial begin t = 0; reset = 0; port1_state = 0; port2_state = 0; refresh = 0; refresh_cnt = 0; need_refresh = 0; sd_cmd = 0; SDRAM_A = 0; SDRAM_BA = 0;
	port1_ack = 0; port2_ack = 0; oe_latch = 0; we_latch = 0; for (int i = 0; i < 4; i++) addr_last[i] = 0;
	for (int i = 0; i < 2; i++) begin addr_last2[i] = 0; addr_latch[i] = 0; port[i] = 0; ds[i] = 0; din_latch[i] = 0; end end
'''
for n, f in enumerate(sys.argv[1:]):
    t = open(f).read()
    def sub(pat, new, k=1):
        global t
        t, m = re.subn(pat, new, t, flags=re.S)
        assert m == k, (pat, m)
    sub(r'\nendmodule', '\n' + ZERO + 'endmodule')
    sub(r'addr_latch_next\[2\];', 'addr_latch_next[2];')
    sub(r'endcase;', 'endcase', 3)
    if n:
        sub(r'module sdram\b', 'module sdram_de10')
        sub(r'altddio_out\s*#\(.*?sdramclk_ddr\s*\(.*?\);', '')
        sub(r'inout\s+reg \[15:0\] SDRAM_DQ', 'inout [15:0] SDRAM_DQ')
        sub(r'output reg(\s+SDRAM_DQM[LH])', r'output\1', 2)
        sub(r'assign SDRAM_CKE', "reg [15:0] dq10r = 16'bz;\nassign SDRAM_DQ = dq10r;\nassign SDRAM_CKE")
        sub(r'SDRAM_DQ <=', 'dq10r <=', 3)
    open(f, 'w').write(t)
PY
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pmcr3_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s mcr3_sdram_tb -o "$O/$n.vvp" tb/de25/mcr3_sdram_model.sv "$d" "$O/de10.sv" sys/de25/de25_sdram_clk.sv \
		tb/de25/mcr3_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL mcr3_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps [^@]*@.*/\1/p' de25/core_mhz); CP=$(sed -n 's/.*@\([0-9]*\)ps$/\1/p' de25/core_mhz)
# pad delays: the clock pin (DC), the commands (CO), clock out + data in (R). Two guesses, fast and slow; two from the first MCR2
# fit's report, fast and slow; the second fit's slow corner with the data 1.5 ns later than tAC (de25/NOTES.md)
i=0
for r in 0:0:200 0:1100:4400 1700:900:0 4900:2200:0 4400:2200:1500; do
	i=$((i + 1)); IFS=: read -r a b e <<-X
	$r
	X
	set -- "$a" "$b" "$e"
	run "r$i" "$O/de25.sv" PH="$PH" CP="$CP" DC="$1" CO="$2" R="$3"
	echo "phases $PH and $CP ps, delays $r: $(grep -v finish "$O/r$i.log" | tr '\n' ' ')"
	grep -q '^PASS' "$O/r$i.log" || fail=1
	for s in chip capture; do
		w=; k=0
		for ph in $(seq 0 12); do
			if [ $s = chip ]; then p="PH=$((ph * 1000)) CP=$CP"; else p="PH=$PH CP=$((ph * 1000))"; fi
			# shellcheck disable=SC2086
			run sw "$O/de25.sv" $p DC="$1" CO="$2" R="$3" READS=300
			if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; k=$((k + 1)); fi
		done
		echo "sweep of the $s clock, delays $r, phases that pass (ns):$w"
		for m in -200 200; do                                  # the build's phase with 0.2 ns to spare on both sides
			if [ $s = chip ]; then p="PH=$((PH + m)) CP=$CP"; else p="PH=$PH CP=$((CP + m))"; fi
			# shellcheck disable=SC2086
			run sw "$O/de25.sv" $p DC="$1" CO="$2" R="$3" READS=300
			grep -q '^PASS' "$O/sw.log" || { echo "FAIL mcr3_sdram: the $s clock $m ps from the build's phase"; fail=1; }
		done
		[ $k -lt 13 ] || { echo "FAIL mcr3_sdram: the sweep has no edge"; fail=1; }
	done
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" PH="$PH" CP="$CP" READS=3000
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL [a-z]|port 1)' "$O/$1.log" | cut -c1-110)"; fi
}
fault rate  "upstream's refresh interval"            "s/10'd560/10'd842/"
fault early "a start-up wait of 150 us"              "s/14'd16200/14'd12000/"
fault refs  "two refreshes at the start"             "s/reset >= 6 && reset <= 20/reset >= 6 \&\& reset <= 8/"
fault edge  "the pads sampled on the controller's clock" "s/always @\(posedge CLK_CAP\) dq_cap/always @(posedge clk) dq_cap/"
fault cl    "CL3 in the mode register"               "s/CAS_LATENCY *= 3'd2;/CAS_LATENCY = 3'd3;/"
fault ap    "no auto precharge"                      "s/4'b0010, addr_latch\[1\]/4'b0000, addr_latch[1]/"
fault oe    "the data bus never released"            "s/dq_oe  <= 1'b0;/;/"
fault trcd  "one clock from ACTIVE to READ"          "s/RASCAS_DELAY   = 3'd2;/RASCAS_DELAY = 3'd1;/"
fault trfc  "an ACTIVE right after a refresh"        "s/refresh <= 1'b1;/refresh <= 1'b0;/"
fault busy  "a refresh while port 1 is at work"      "s/need_refresh && !we_latch\[0\] && !oe_latch\[0\]/need_refresh/"
fault wait  "a refresh in front of a waiting port 1" "s/ && next_port\[0\] == PORT_NONE\)/)/"
fault mask  "the byte masks turned over"             "s/<= ~ds\[1\]/<= ds[1]/"
[ $fail = 0 ] && echo "mcr3_sdram: PASS" || { echo "mcr3_sdram: FAIL"; exit 1; }
