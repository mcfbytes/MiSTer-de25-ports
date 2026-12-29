#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL, as de25/files_de25.qip lists it, analysed as VHDL-93 by GHDL and written as one Verilog netlist,
# OUT/arcadia_core.v05 (Verilog-2005: a port is called int, a word of SystemVerilog). The RAM modules of
# de25/rtl/ram_a5.sv stay instances. usage: tb/de25/arcadia_vhdl.sh OUT
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/arcadia_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
G="--std=93c --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G -Wno-hide $F
# shellcheck disable=SC2086
ghdl --synth $G --no-formal --out=verilog arcadia_core > "$O/arcadia_core.v05" 2> "$O/arcadia_core.err" ||
	{ cat "$O/arcadia_core.err"; echo "arcadia_vhdl: FAIL"; exit 1; }
[ -s "$O/arcadia_core.v05" ] || { cat "$O/arcadia_core.err"; echo "arcadia_vhdl: FAIL, no netlist"; exit 1; }
# every net of the core has one driver: no warning but hidden names and a5_dpram, whose module is ram_a5.sv's
w=$(grep -E ':(warning|error):' "$O/arcadia_core.err" | grep -vE 'instance "ram" of component "a5_dpram" is not bound|\(in default configuration of dpram\(SYN\)\)' || true)
[ -z "$w" ] || { echo "$w"; echo "arcadia_vhdl: FAIL, a warning not allowed here"; exit 1; }
! grep '// resolver' "$O/arcadia_core.v05" || { echo "arcadia_vhdl: FAIL, a net with two drivers"; exit 1; }
# GHDL writes every name in lower case; arcadia.sv connects this one port in upper case, which VHDL does not tell apart
sed -i 's/\bosd_status\b/OSD_STATUS/g' "$O/arcadia_core.v05"
echo "arcadia_vhdl: $O/arcadia_core.v05, $(wc -l < "$O/arcadia_core.v05") lines"
