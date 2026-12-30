#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as one Verilog netlist (GHDL), for the benches. de25: the files of de25/files_de25.qip.
# de10: rtl/ as upstream has it, with galaga_dpram_ref.vhd for its altsyncram, one expression zero-extended and
# `entity` written where rtl/ leaves it out (de25/NOTES.md, "The DE10 side of the benches").
# usage: tb/de25/galaga_net.sh de25|de10 OUTDIR   (GHDL on PATH)
set -eu
cd "$(dirname "$0")/../.."
M=$1; rm -rf "$2/w_$M"; mkdir -p "$2/w_$M"; O=$(cd "$2" && pwd)
V=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
if [ "$M" = de10 ]; then
	sed -E "s/unsigned\('([01])' & \(hcnt\(1 downto 0\)\) xor \(flip_hs & flip_hs\)\)/unsigned(('\1' \& (hcnt(1 downto 0))) xor ('0' \& flip_hs \& flip_hs))/; s/: work\.dpram/: entity work.dpram/" rtl/galaga.vhd > "$O/galaga_ref.vhd"
	[ "$(grep -c "'0' & flip_hs & flip_hs" "$O/galaga_ref.vhd")" = 2 ] || { echo "FAIL galaga_net: the two expressions were not found"; exit 1; }
	V="$(echo "$V" | grep -v 'ram_a5.vhd\|galaga_a5.vhd') tb/de25/galaga_dpram_ref.vhd $O/galaga_ref.vhd"
fi
F="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir=."
ROOT=$PWD
# ghdl -m leaves its object files where it runs: in the work directory
A=$(for f in $V; do case $f in (/*) echo "$f" ;; (*) echo "$ROOT/$f" ;; esac; done)
# shellcheck disable=SC2086
(cd "$O/w_$M" && ghdl -i $F $A && ghdl -m $F galaga > "$O/$M.ghdl" 2>&1 && ghdl --synth $F --out=verilog galaga > "$O/galaga_$M.v" 2>> "$O/$M.ghdl") ||
	{ grep -i error "$O/$M.ghdl" | head; echo "FAIL galaga_net: $M"; exit 1; }
# ghdl itself stops on an inferred latch
