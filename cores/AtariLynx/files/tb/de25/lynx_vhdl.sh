#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) as one Verilog netlist: OUT/LynxTop.v. The RAM of
# de25/rtl/lynx_ram_a5.sv stays an instance. usage: tb/de25/lynx_vhdl.sh OUT   (needs GHDL)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/lynx_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
# shellcheck disable=SC2086
ghdl --synth $G --latches --out=verilog LynxTop > "$O/LynxTop.v" 2> "$O/LynxTop.err" ||
	{ grep -A3 'error' "$O/LynxTop.err"; echo "lynx_vhdl: FAIL"; exit 1; }
grep -q '^module LynxTop' "$O/LynxTop.v" || { echo "lynx_vhdl: FAIL, no module LynxTop in the netlist"; exit 1; }
[ "$(grep -c 'lynx_a5_tdp' "$O/LynxTop.v")" -ge 2 ] || { echo "lynx_vhdl: FAIL, the two RAMs are not instances"; exit 1; }
grep -i 'latch' "$O/LynxTop.err" && { echo "lynx_vhdl: FAIL, a latch"; exit 1; }
# a signal nothing writes, a combinational loop, an unbound entity: none may appear, but for the RAM that is Verilog
grep -E 'Wnowrite|Wlogic-loop|Wbinding|never assigned|no assignment' "$O/LynxTop.err" |
	grep -vE 'rtl/lynx_ram_a5\.vhd:.* component "lynx_a5_tdp" is not bound' && { echo "lynx_vhdl: FAIL"; exit 1; }
echo "lynx_vhdl: PASS, $O/LynxTop.v $(wc -l < "$O/LynxTop.v") lines"
