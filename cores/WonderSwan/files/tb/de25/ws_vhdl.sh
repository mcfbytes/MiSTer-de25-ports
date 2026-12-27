#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) analysed by GHDL and written as one Verilog netlist for the
# benches: OUT/swantop.v, module SwanTop. a5_tdp (ram_a5.sv) stays an instance. usage: tb/de25/ws_vhdl.sh OUT
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/ws_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
# shellcheck disable=SC2086
ghdl --synth $G --latches --out=verilog SwanTop > "$O/swantop.v" 2> "$O/swantop.err" ||
	{ grep -A3 'error' "$O/swantop.err"; echo "ws_vhdl: FAIL"; exit 1; }
sed -i 's/^module [sS]wan[tT]op\b/module SwanTop/' "$O/swantop.v"
grep -q '^module SwanTop' "$O/swantop.v" || { echo "ws_vhdl: FAIL, no module SwanTop"; exit 1; }
# GHDL writes Verilog 2005; "packed", a port in gpu_bg.vhd and sprites.vhd, is a keyword to the SystemVerilog readers
sed -i 's/\bpacked\b/packed_/g' "$O/swantop.v"
! grep -i 'latch' "$O/swantop.err" || { echo "ws_vhdl: FAIL, latches (above)"; exit 1; }
echo "ws_vhdl: $O/swantop.v $(wc -l < "$O/swantop.v") lines"
