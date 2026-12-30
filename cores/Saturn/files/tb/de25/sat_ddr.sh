#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_ddr.sh [scratch dir]: the DDR clients and upstream's rtl/ddram.sv under the same traffic, each at its board's
# latency: data, times, a busy port, stopped clocks, resets, planted faults. 4 minutes (de25/NOTES.md, "Checks")
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
W=${1:-$here/tb/de25/work/sat_ddr}; mkdir -p "$W"
T=$here/tb/de25 R=$here/de25/rtl P=-Psat_ddr_tb
run() { # NAME CLIENTS CACHE [iverilog options]
	local n=$1 c=$2 h=$3; shift 3
	"${IVERILOG:-iverilog}" -g2012 -s sat_ddr_tb -o "$W/$n.vvp" "$@" "$R/ram_a5.sv" "$R/sat_ram_a5.sv" "$h" "$c" \
		"$T/sat_ddr_tb.sv" > "$W/$n.err" 2>&1 || { grep -v '^.*sorry: constant selects' "$W/$n.err"; exit 1; }
	"${VVP:-vvp}" -n "$W/$n.vvp" > "$W/$n.log" 2>&1 || :
}
D=$R/ddram_a5.sv H=$R/sat_ramh_cache.sv
LL="$T/sat_ddr_ll.sv $here/sys/de25/ddr_ll.sv $here/sys/de25/ddr_axi4.sv $here/sys/lw_cdc.sv"
# shellcheck disable=SC2086
"${IVERILOG:-iverilog}" -g2012 -DMISTER_LW -s sat_ddr_cal -o "$W/cal.vvp" $LL > "$W/cal.err" 2>&1 || { cat "$W/cal.err"; exit 1; }
"${VVP:-vvp}" -n "$W/cal.vvp" | grep -E 'CAL|PASS|FAIL' | tee "$W/cal.log"; grep -q '^PASS' "$W/cal.log"
# shellcheck disable=SC2086
run ll "$D" "$H" $P.OPS=1500 -DLL -DMISTER_LW $LL
run port "$D" "$H" $P.OPS=1500
tr -d '\r' < "$here/rtl/ddram.sv" | sed -f "$T/sat_ddr_up.sed" > "$W/up_ddram.sv"
run upstream "$W/up_ddram.sv" "$H" -DUPSTREAM $P.OPS=1500
echo "ns an operation: upstream on the DE10's DDR3 | the port on ddr_ll and a memory model | on a memory with one fixed latency"
paste -d'|' <(grep TIME "$W/upstream.log") <(grep TIME "$W/ll.log" | sed 's/.*|//') <(grep TIME "$W/port.log" | sed 's/.*|//')
grep -q '^PASS' "$W/ll.log" && echo "PASS sat_ddr, on ddr_ll and a memory model" || { grep FAIL "$W/ll.log"; exit 1; }
grep '^PASS' "$W/port.log" || { grep FAIL "$W/port.log"; exit 1; }
grep '^PASS' "$W/upstream.log" || { grep FAIL "$W/upstream.log"; exit 1; }
run busy "$D" "$H" $P.OPS=1500 $P.BUSYPC=40
grep -q '^PASS' "$W/busy.log" && echo "PASS sat_ddr, a port that is busy 40 % of the time" || { grep FAIL "$W/busy.log"; exit 1; }
fault() { # NAME FILE(D|H) SED
	local d=$D h=$H
	if [ "$2" = D ]; then d=$W/$1.sv; sed "$3" "$D" > "$d"; ! cmp -s "$d" "$D" || { echo "FAIL $1 changed nothing"; exit 1; }
	else h=$W/$1.sv; sed "$3" "$H" > "$h"; ! cmp -s "$h" "$H" || { echo "FAIL $1 changed nothing"; exit 1; }; fi
	run "$1" "$d" "$h" $P.OPS=800
	if grep -q '^PASS' "$W/$1.log"; then echo "FAIL planted fault $1 not seen"; exit 1; fi
	echo "PASS planted fault $1 seen: $(grep -m1 FAIL "$W/$1.log")"
}
fault no_update   H 's/if (lw & ~w_wait & |hit)/if (1'"'"'b0)/'
fault early_half  H 's/wire        block = .*/wire block = 1'"'"'b0;/'
fault write_race  H 's/wire w_wait   = |im | wu | sweep;/wire w_wait = 1'"'"'b0;/'
fault no_drop     D 's/DDRAM2_DOUT_READY & o_drop == 5.d0 & ~rst_pulse/DDRAM2_DOUT_READY/'
fault no_flush    D 's/ext_wr <= b_wack | o_wack;/ext_wr <= 1'"'"'b0;/'
fault last_word   D 's/v_tail <= {.*/v_tail <= 2'"'"'b00;/'
fault stale_ahead D 's/^\t\tv_ok\[~vc\] <= 1.b0; v_pf <= 1.b0;//'
