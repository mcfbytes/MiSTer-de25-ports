#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Z80's VHDL as the build lists it (T80pa on top), as a Verilog netlist by GHDL, for the simulators. In the netlist the port DIRSet
# is written as the core writes it.
# usage: tb/de25/snk_t80.sh OUT.v
set -eu
O=$(dirname "$1")/t80_vhdl; rm -rf "$O"; mkdir -p "$O"
# the files of the build, untouched, in the order the parts need; no repair here, or the bench hides what Quartus refuses
P= T= TOP=
for f in $(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/\1/p' de25/files_de25.qip); do
	case $f in *T80pa*) TOP="de25/$f";; */T80_a5.vhd | */T80.vhd) T="de25/$f";; *) P="$P de25/$f";; esac
done
# shellcheck disable=SC2086
ghdl -a --std=08 -fsynopsys --workdir="$O" $P $T $TOP 2> "$O/err" || { grep error "$O/err"; exit 1; }
ghdl --synth --latches --std=08 -fsynopsys --syn-binding --workdir="$O" --out=verilog T80pa > "$1" 2> "$O/err" || { grep error "$O/err"; exit 1; }
sed -i '/^module T80pa/,$ s/\bDIRSet\b/DIRSET/g' "$1"
grep -q '^module t80_reg' "$1" && grep -q '^module T80pa' "$1" || { echo "the netlist is not whole"; exit 1; }
