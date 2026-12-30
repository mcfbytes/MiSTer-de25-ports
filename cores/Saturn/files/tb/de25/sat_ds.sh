#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_ds.sh [scratch dir]: the dual-SDRAM revision's memories on strict models of the SDRAM module: data, upstream's RAM-H
# wait clock for clock, refresh, the switch, planted faults; and one table for both revisions and both boards. 15 minutes
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
W=${1:-$here/tb/de25/work/sat_ds}; mkdir -p "$W"
T=$here/tb/de25 R=$here/de25/rtl P=-Psat_ddr_tb N=${SAT_OPS:-800}
tr -d '\r' < "$here/rtl/ddram.sv"  | sed -f "$T/sat_ddr_up.sed"    > "$W/up_ddram.sv"
tr -d '\r' < "$here/rtl/sdram2.sv" | sed -f "$T/sat_sdram2_up.sed" > "$W/up_sdram2.sv"
run() { # NAME FILES [iverilog options]
	local n=$1 f=$2; shift 2
	# shellcheck disable=SC2086
	"${IVERILOG:-iverilog}" -g2012 -s sat_ddr_tb -DMISTER_DE25 -o "$W/$n.vvp" "$@" "$R/ram_a5.sv" "$R/sat_ram_a5.sv" "$R/sat_ramh_cache.sv" \
		$f "$T/sat_ddr_tb.sv" > "$W/$n.err" 2>&1 || { grep -v 'sorry\|warning' "$W/$n.err"; exit 1; }
	"${VVP:-vvp}" -n "$W/$n.vvp" > "$W/$n.log" 2>&1 || :
}
S=$R/sdram2_a5.sv D=$R/ddram_ds_a5.sv M="$here/sys/de25/de25_sdram_clk.sv $T/sat_sdram_model.sv $W/up_sdram2.sv"
pids=
run de10_single "$W/up_ddram.sv" -DUPSTREAM $P.OPS="$N" & pids="$pids $!"
run de10_dual "$W/up_ddram.sv $W/up_sdram2.sv" -DUPSTREAM -DDUAL $P.OPS="$N" & pids="$pids $!"
run de25_single "$R/ddram_a5.sv" $P.OPS="$N" & pids="$pids $!"
run de25_dual "$S $D $M" -DDUAL $P.OPS="$N" & pids="$pids $!"
for rt in 2000 7600; do run "rt$rt" "$S $D $M" -DDUAL $P.OPS=300 $P.TR=6 $P.RT=$rt & pids="$pids $!"; done
for p in $pids; do wait "$p"; done
echo "ns an operation: DE10 single | DE10 dual | DE25 single (one fixed latency) | DE25 dual"
paste -d'|' <(grep TIME "$W/de10_single.log") <(grep TIME "$W/de10_dual.log" | sed 's/.*|//') <(grep TIME "$W/de25_single.log" | sed 's/.*|//') \
	<(grep TIME "$W/de25_dual.log" | sed 's/.*|//')
for n in de10_single de10_dual de25_single de25_dual rt2000 rt7600; do
	grep -q '^PASS' "$W/$n.log" && echo "PASS sat_ds $n $(grep MODULE "$W/$n.log" || :)" || { echo "FAILED: sat_ds $n"; grep FAIL "$W/$n.log" | head; exit 1; }
done
fault() { # NAME FILE(S|D) SED
	local s=$S d=$D
	if [ "$2" = S ]; then s=$W/$1.sv; sed "$3" "$S" > "$s"; ! cmp -s "$s" "$S" || { echo "FAIL $1 changed nothing"; exit 1; }
	else d=$W/$1.sv; sed "$3" "$D" > "$d"; ! cmp -s "$d" "$D" || { echo "FAIL $1 changed nothing"; exit 1; }; fi
	run "$1" "$s $d $M" -DDUAL $P.OPS=200 $P.TR=6
	if grep -q '^PASS' "$W/$1.log"; then echo "FAIL planted fault $1 not seen" | tee "$W/$1.res"; else echo "PASS planted fault $1 seen: $(grep -m1 FAIL "$W/$1.log")" | tee "$W/$1.res"; fi
}
pids=
fault trcd       S "s/x_rcd\[s_a\] <= 2'd2/x_rcd[s_a] <= 2'd1/" & pids="$pids $!"
fault under_wr   S "s/ & ~(h_op == H_WR);/;/" & pids="$pids $!"
fault trrd       S "s/a_no  = l_act | wp_e;/a_no  = l_act;/;s/c_no = cs_lo \& wp_e/c_no = 1'b0/;s/ & ~(h_op == H_WR & h_t <= 4'd4);/;/" & pids="$pids $!"
fault rows       S "s/h_late <= h_opn & h_or\[19\] == addr\[19\] & ~w_hit;/h_late <= 1'b0;/" & pids="$pids $!"
fault hit_any    S "s/w_hit = h_opn & h_or == addr\[19:10\]/w_hit = h_opn/" & pids="$pids $!"
fault mask       S "s/ & ~(|x_a\[g\]\[23:22\] & rd_h\[0\]);/;/" & pids="$pids $!"
fault late_word  S "s/\.we(rp_v\[5\] & rp_h\[5\])/.we(rp_v[4] \& rp_h[4])/" & pids="$pids $!"
fault late_flag  S "s/^assign late     = .*/assign late = 1'b0;/" & pids="$pids $!"
fault late_half  S "s/late_q <= d0;/late_q <= d1;/" & pids="$pids $!"
for p in $pids; do wait "$p"; done; pids=
fault order      S "s/ & x_t\[0\] == x_t\[1\]);/ \& 1'b0);/" & pids="$pids $!"
fault no_refresh S "s/x_pre\[1\] <= 3'd2; rf_on <= 1'b0; rf_n <= .*; end/x_pre[1] <= 3'd2; rf_on <= 1'b0; end/" & pids="$pids $!"
fault switch     S "s/if (ready \&\& !en_s\[2\]) lost <= 1'b1;/lost <= ready \& ~en_s[2];/" & pids="$pids $!"
fault pins       S "s/= pin_oe ? p_ba/= 1'b1 ? p_ba/" & pids="$pids $!"
fault old_words  D "s/wire         fv   = v \& vtag == {ID, gen};/wire fv = v \& vtag[4:2] == ID;/" & pids="$pids $!"
fault no_flush   D "s/ext_wr <= ack\[6\].*/ext_wr <= 1'b0;/" & pids="$pids $!"
fault flip       D "s/v_hid <= v_last\[9:4\];/v_hid <= v_last[9:4] - 6'd1;/" & pids="$pids $!"
fault stale      D "s/(wchk \& t == wl)/1'b0/" & pids="$pids $!"
for p in $pids; do wait "$p"; done
! grep -l '^FAIL' "$W"/*.res || { echo "FAILED: sat_ds"; exit 1; }
echo "PASSED: sat_ds"
