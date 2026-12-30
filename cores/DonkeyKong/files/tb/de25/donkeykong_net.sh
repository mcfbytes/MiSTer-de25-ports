#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The two processors (VHDL, T80pa and t48_core) as one Verilog netlist (GHDL), for the benches. The DE10 builds the same files.
# usage: tb/de25/donkeykong_net.sh OUTDIR   (GHDL on PATH)
set -eu
cd "$(dirname "$0")/../.."
rm -rf "$1/w_net"; mkdir -p "$1/w_net"; O=$(cd "$1" && pwd)
ROOT=$PWD
# T80 packages first: ghdl --synth analyses in the order given
A=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/\1/p' de25/files_de25.qip | grep -v dkong_dpram | sed "s|^|$ROOT/de25/|")
F="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide"
# shellcheck disable=SC2086
(cd "$O/w_net" && : > "$O/cpus.v" && : > "$O/net.ghdl" && for t in T80pa t48_core; do
	ghdl --synth $F --out=verilog $A -e $t > $t.v 2>> "$O/net.ghdl" || exit 1
	cat $t.v >> "$O/cpus.v"
done) || { grep -i error "$O/net.ghdl" | head; echo "FAIL donkeykong_net"; exit 1; }
