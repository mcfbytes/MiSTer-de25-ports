#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/common/ide.v clock by clock (tb/de25/ide_late_tb.sv): commands, register writes and resets of a program that does not wait,
# swept over the host's poll and answer, and 1500 random programs; every sector of the disk is compared. The DE10's text and the
# planted faults must fail. de25/DISK-LANE.md, "The rule"
# usage: tb/de25/ide_late.sh   (needs Verilator 5)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "ide_late.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/ide_late; rm -rf "$O"; mkdir -p "$O"; bad=0
while IFS='|' read -r name want def expr; do
	mkdir "$O/$name"; sed "$expr" rtl/common/ide.v > "$O/$name/ide.v"
	case $name in de25|de10) ;; *) if cmp -s rtl/common/ide.v "$O/$name/ide.v"; then echo "FAIL $name: nothing planted"; bad=1; fi ;; esac
	verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN $def --top-module ide_late_tb -Mdir "$O/$name/obj" -o tb \
		tb/de25/ide_late_tb.sv "$O/$name/ide.v" > "$O/$name/build" 2>&1 || { grep -A3 '%Error' "$O/$name/build"; exit 1; }
	a=; [ $want = PASS ] || a=+STOP; [ $name != host_view ] || a="+STOP +OVER"; timeout 900 "$O/$name/obj/tb" $a > "$O/$name/log" 2>&1 || :
	if grep -q "^$want" "$O/$name/log"; then echo "ok   $name: $(grep -E '^(PASS|FAIL)' "$O/$name/log")"; else echo "FAIL $name, wanted $want:"; head -12 "$O/$name/log"; bad=1; fi
	[ "$name" = de25 ] && grep -E '^(srst|never|fresh|soak)' "$O/$name/log"
done <<'L'
de25|PASS|-DMISTER_DE25=1|
de10|FAIL|-DOLD_PORT|
answer|FAIL|-DMISTER_DE25=1|s/~((newer | cmd_wr | rst_now) \&\& mgmt_address < 6)/1'b1/
same_clock|FAIL|-DMISTER_DE25=1|s/(newer | cmd_wr | rst_now)/newer/
unread|FAIL|-DMISTER_DE25=1|s/mgmt_address == 5 \&\& polled)/mgmt_address == 5)/
command|FAIL|-DMISTER_DE25=1|s/(cmd_wr \&\& ~keep)/cmd_wr/
poll_clock|FAIL|-DMISTER_DE25=1|s/ \&\& ~seen \&\& ~mgmt_poll;/ \&\& ~seen;/
reset|FAIL|-DMISTER_DE25=1|s/(sw_reset \&\& ~keep)/sw_reset/
registers|FAIL|-DMISTER_DE25=1|s/cmd_wr \&\& own\[[12]\]/1'b0/
host_view|FAIL|-DMISTER_DE25=1|s/g_vis = ~status\[7\]/g_vis = 1/
L
if [ $bad = 0 ]; then echo "PASSED: ide_late"; else echo "FAILED: ide_late"; exit 1; fi
