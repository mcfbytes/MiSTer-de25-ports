#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) analysed by GHDL and written as a Verilog netlist:
# OUT/mlcvhdl.v, module TG68KdotC_Kernel. GHDL writes a latch without a word: mlc_top.sh, which runs this, looks for it (loops).
# usage: sh tb/de25/mlc_vhdl.sh OUT   env: FAULT (mlc_top.sh F)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/mlc_vhdl.sh OUT}
rm -rf "${O:?}/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$F" ] || { echo "mlc_vhdl: FAIL, no VHDL files"; exit 1; }
case ${FAULT:-} in *.vhd\|*)   # a changed copy of one file
	f=${FAULT%%|*}; c=$O/ghdl/${f##*/}; sed "${FAULT#*|}" "$f" > "$c"
	! cmp -s "$f" "$c" || { echo "mlc_vhdl: FAIL, the fault changes nothing"; exit 1; }
	F=$(printf '%s\n' "$F" | sed "s#.*/${f##*/}\$#$c#");; esac
G="--std=93 -fexplicit -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
e=TG68KdotC_Kernel
# shellcheck disable=SC2086
ghdl --synth $G --latches --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" ||
	{ grep -A3 'error' "$O/$e.err"; echo "mlc_vhdl: FAIL $e"; exit 1; }
sed "s/^module tg68kdotc_kernel\b/module $e/I" "$O/$e.v" > "$O/mlcvhdl.v"
grep -q "^module $e" "$O/mlcvhdl.v" || { echo "mlc_vhdl: FAIL, no module $e"; exit 1; }
echo "mlc_vhdl: PASS, $O/mlcvhdl.v $(wc -l < "$O/mlcvhdl.v") lines"
