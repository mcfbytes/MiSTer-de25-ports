#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The CD's words at the download lane's pace (megacd_cdw_tb.sv): every word of a data sector, a CDDA sector and a
# subcode block must reach its consumer. Controls: the DE10's block passes at the link's pace and fails at the lane's.
# usage: tb/de25/megacd_cdw.sh   needs ghdl >= 4 and iverilog >= 12 on PATH
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/megacd_cdw.XXXXXX"); trap 'rm -rf "$O"' EXIT
F="--std=08 -frelaxed -fsynopsys -Wno-hide -Wno-binding --workdir=$O"
# shellcheck disable=SC2086
ghdl -a $F rtl/CEGen.vhd rtl/MCD/CDC.vhd rtl/MCD/CDDA.vhd
# every register starts at 0, as the device powers up
# shellcheck disable=SC2086
for e in cdc cd_dac; do ghdl --synth $F --out=verilog $e 2>/dev/null | sed "s/^module \(CDC\|CD_DAC\)\>/module $e/" > "$O/$e.v"; done
blk() { # ARGS OUT: from cdc_wr's declaration (either form) to the end of its block, preprocessed
	mkdir -p "$O/$2"
	tr -d '\r' < MegaCD.sv | sed -n "/^\/\/extend cdc_wr/,/^\/\/\/\/\/\/\/\//p" > "$O/$2/raw"
	# the three registers the build declares further up
	{ echo 'reg cdc_wait = 0, cdc_wr = 0; reg [15:0] cdc_d = 0;'; cat "$O/$2/raw"; } > "$O/$2/raw2"
	if [ "$1" = -DMISTER_DE25 ]; then iverilog -E $1 -o "$O/$2/pp" "$O/$2/raw2"; else iverilog -E -o "$O/$2/pp" "$O/$2/raw"; fi
	sed "/^\`line/d" "$O/$2/pp" > "$O/$2/cdw_block.vh"
	grep -q 'cdc_wr' "$O/$2/cdw_block.vh" || { echo "FAILED megacd_cdw: no block"; exit 1; }
}
blk -DMISTER_DE25 de25; blk "" de10
r=0
arm() { # NAME WANT DIR ARGS...
	n=$1 w=$2 d=$3; shift 3
	iverilog -g2012 -DMISTER_DE25 -I "$O/$d" "$@" -s megacd_cdw_tb -o "$O/$n.vvp" tb/de25/megacd_cdw_tb.sv "$O/cdc.v" "$O/cd_dac.v" rtl/MCD/CDDA_FIFO.v \
		> "$O/$n.err" 2>&1 || { grep -m5 error "$O/$n.err"; echo "FAILED megacd_cdw: $n does not compile"; exit 1; }
	vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
	if grep -q '^PASS' "$O/$n.log"; then g=PASS; else g=FAIL; fi
	[ $g = "$w" ] && s=ok || { s=FAIL; r=1; }
	echo "$s   $n: $g, expected $w ($(grep -m1 '^a data\|^FAIL' "$O/$n.log"); $(tail -1 "$O/$n.log"))"
}
P=megacd_cdw_tb
arm de25_gap5 PASS de25 -DHAVE_WAIT -P$P.GAP=5 -P$P.SECTORS=3
arm de25_gap4 PASS de25 -DHAVE_WAIT -P$P.GAP=4
arm de25_gap6 PASS de25 -DHAVE_WAIT -P$P.GAP=6
arm de10_link PASS de10 -P$P.SLOW=16
arm de10_lane FAIL de10 -P$P.GAP=5 -P$P.SECTORS=1
mkdir "$O/short"; sed 's/cdc_cnt == 5) cdc_wr/cdc_cnt == 1) cdc_wr/' "$O/de25/cdw_block.vh" > "$O/short/cdw_block.vh"
cmp -s "$O/de25/cdw_block.vh" "$O/short/cdw_block.vh" && { echo "FAIL short: nothing planted"; r=1; }
arm short_low FAIL short -DHAVE_WAIT -P$P.SECTORS=1
[ $r = 0 ] && echo "PASS megacd_cdw.sh" || { echo "FAILED megacd_cdw.sh"; exit 1; }
