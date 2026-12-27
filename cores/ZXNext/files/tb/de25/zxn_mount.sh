#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The automatic mount of boot.vhd against the core's start (tb/de25/zxn_mount_tb.sv), with the DE10's text and shell reset and with the DE25's.
# usage: tb/de25/zxn_mount.sh    Needs Icarus 12 or later. What it shows is in de25/NOTES.md, "The automatic mount".
set -eu
cd "$(dirname "$0")/../.."
command -v iverilog >/dev/null || { echo "zxn_mount.sh: needs iverilog" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
T=$(mktemp -d "$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/zxn_mount.XXXXXX"); trap 'rm -rf "$T"' EXIT
# hps_io's port list uses names declared below it, which Icarus 13 and later refuse unless told
printf 'module probe; endmodule\n' > "$T/probe.v"; IV="iverilog -g2012 -gno-strict-declaration -Wno-declaration-after-use"
$IV -t null "$T/probe.v" >/dev/null 2>&1 || IV="iverilog -g2012"
cut_() { # FILE FIRST-LINE-PATTERN: from there to the first line that is only `end`
	awk -v p="$2" '!on && $0 ~ p { on = 1 } on { print } on && /^end\r?$/ { ok = 1; exit } END { exit !ok }' "$1" || { echo "FAILED: $2 not found in $1" >&2; exit 1; }
}
head_='module zxn_rst(input clk50, input clk100, input start, input [31:30] gp_out, output reset, output held);'
{ echo "$head_ parameter [20:0] INIT_HOLD = 21'd1999999;"; echo '`define DE25_I(v) = v'
  echo 'wire clk_lw = clk50, hps_hold = 1'"'"'b0; reg rst_lw = 1; always @(posedge clk50) rst_lw <= ~start;'
  echo 'wire fabric_release = start, released;'
  cut_ sys/de25/sys_top_de25.sv '^reg [[]20:0[]] init_cnt'; cut_ sys/de25/sys_top_de25.sv '^reg       reset_req'
  grep '^assign released = ' sys/de25/sys_top_de25.sv; echo 'assign held = ~released; endmodule'; } > "$T/rst25.sv"
# the control: released as it was before the framework's change, up at the release
sed 's/^assign released = .*/assign released = fabric_release \& ~rst_lw;/' "$T/rst25.sv" > "$T/rstold.sv"
[ "$(grep -c '^assign released = fabric_release & ~rst_lw & init_done;' "$T/rst25.sv")" = 1 ] && ! cmp -s "$T/rst25.sv" "$T/rstold.sv" || { echo "FAILED: released moved"; exit 1; }
{ echo "$head_"; echo 'wire clock = clk100 & start, FPGA_CLK2_50 = clk50;'
  cut_ sys/sysmem.sv '^reg init_reset_n = 0;'; cut_ sys/sys_top.v '^reg reset_req = 0;'
  echo 'assign reset = ~init_reset_n | reset_req; assign held = ~init_reset_n; endmodule'; } > "$T/rst10.sv"
grep -q "INIT_HOLD = 21'd1999999" sys/de25/sys_top_de25.sv && grep -q "INIT_HOLD *= 21'd1999999" de25/de25_top.sv || { echo "FAILED: INIT_HOLD moved"; exit 1; }
echo '`define BUILD_DATE "000000"' > "$T/build_id.v"
SRC="tb/de25/zxn_mount_tb.sv ZXNext.sv sys/hps_io.sv sys/sd_card.sv rtl/mister/ddram.sv rtl/mister/rtc.sv"
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)"/-D\1/p' ZXNext_DE25.qsf)
lw=$(ls sys/lw_cdc.sv)
# shellcheck disable=SC2086
$IV -s zxn_mount_tb -I"$T" -I. -Isys -o "$T/de10" $SRC "$T/rst10.sv" > "$T/c10" 2>&1 || { cat "$T/c10"; echo "FAILED: compile de10"; exit 1; }
# shellcheck disable=SC2086
$IV -s zxn_mount_tb $D -I"$T" -I. -Isys -Isys/de25 -o "$T/de25" $SRC $lw "$T/rst25.sv" > "$T/c25" 2>&1 || { cat "$T/c25"; echo "FAILED: compile de25"; exit 1; }
# shellcheck disable=SC2086
$IV -s zxn_mount_tb $D -I"$T" -I. -Isys -Isys/de25 -o "$T/old" $SRC $lw "$T/rstold.sv" > "$T/cold" 2>&1 || { cat "$T/cold"; echo "FAILED: compile old"; exit 1; }
n=0
arm() { # TEXT WANT PLUSARGS
	n=$((n + 1)); x=$1; w=$2; shift 2
	( r=$(vvp -N "$T/$x" "$@" 2>&1 | grep -v '\$finish' | tr '\n' ' ')
	case $r in *"RESULT $w "*) echo "ok   $x $*: $r";; *) echo "FAIL $x $*: $r(wanted: $w)";; esac ) > "$T/log$n" &
}
# the same moments on both, after Main may start: at once on the DE10 (its RESET falls at 20 ms), at SHELL_STAT.released on the DE25
for m in 10000 19900; do arm de10 "no card" +mount=$m; arm de25 card +wait=1 +mount=$m; done; wait
for m in 20100 30000 39900; do arm de10 card +mount=$m; arm de25 card +wait=1 +mount=$m; done; wait
arm de10 card +mount=40100; arm de25 card +wait=1 +mount=40100; arm de25 card +wait=1 +mount=2100
# the controls: with released as it was the same host loses the card until 40 ms, and a soft reset cannot bring it back
for m in 2100 20100 30000; do arm old "no card" +wait=1 +mount=$m; done; wait
arm old "no card" +wait=1 +mount=39900; arm old card +wait=1 +mount=40100; arm old "no card" +wait=1 +mount=30000 +soft=1
# a host that does not wait for released still loses it
arm de25 "no card" +mount=30000; wait
i=0; while [ $i -lt $n ]; do i=$((i + 1)); cat "$T/log$i"; done
if cat "$T"/log* | grep -v -c '^ok ' >/dev/null; then echo "FAILED: zxn_mount"; exit 1; fi
echo "PASSED: zxn_mount, $n arms"
