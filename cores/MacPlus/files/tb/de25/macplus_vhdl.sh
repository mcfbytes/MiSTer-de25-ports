#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list) analysed and synthesised by GHDL, with tg68k.v's generics: an error
# fails. A latch is only written into the netlist, silently: macplus_top.sh, which runs this script, looks for it (loops).
# usage: sh tb/de25/macplus_vhdl.sh
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "macplus_vhdl.sh: needs ghdl" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/macplus_vhdl
rm -rf "$O" && mkdir -p "$O"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$F" ] || { echo "macplus_vhdl: FAIL, no VHDL files"; exit 1; }
case ${FAULT:-} in *.vhd\|*)   # macplus_top.sh F: a changed copy of one file
	f=${FAULT%%|*}; sed "${FAULT#*|}" "$f" > "$O/${f##*/}"; ! cmp -s "$f" "$O/${f##*/}" || { echo "macplus_vhdl: FAIL, the fault changes nothing"; exit 1; }
	F=$(echo "$F" | sed "s#.*/${f##*/}\$#$O/${f##*/}#");; esac
G="--std=93 -fexplicit -frelaxed -fsynopsys --workdir=$O"
# shellcheck disable=SC2086
ghdl -a $G $F
for e in via6522 TG68KdotC_Kernel; do
	g=; [ $e = via6522 ] || g="-gSR_Read=2 -gVBR_Stackframe=2 -gextAddr_Mode=2 -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=2 -gMUL_Hardware=1"
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog $g $e > "$O/$e.v" 2> "$O/$e.err" ||
		{ grep -A3 'error' "$O/$e.err"; echo "macplus_vhdl: FAIL $e"; exit 1; }
	echo "macplus_vhdl: $e, $(wc -l < "$O/$e.v") lines, $(grep -c 'warning' "$O/$e.err" || true) warnings"
done
echo "macplus_vhdl: PASS"
