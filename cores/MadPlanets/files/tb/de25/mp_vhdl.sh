#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as de25/files_de25.qip lists it: legal VHDL-93 (the version both projects build with), then VotraxSound as a Verilog netlist.
# usage: tb/de25/mp_vhdl.sh OUTDIR   env: UPSTREAM=1 takes the DE10's list instead (upstream's two files, not the copies)
set -eu
cd "$(dirname "$0")/../.."
O=$1; mkdir -p "$O/w93" "$O/w08"
F=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
[ -z "${UPSTREAM:-}" ] || F=$(echo "$F" | sed 's@de25/rtl/iir_filter_slow_a5@rtl/sc01a/iir_filter_slow@; s@de25/rtl/sc01a_a5@rtl/sc01a/sc01a@; s@de25/rtl/votrax_sound_a5@rtl/votrax_sound@')
# upstream's sc01a.vhd is not strict VHDL-93 (an expression in a port map); Quartus 17 takes it
# shellcheck disable=SC2086
[ -n "${UPSTREAM:-}" ] || ghdl -a -C --std=93 --workdir="$O/w93" $F 2> "$O/vhdl93.log" || { cat "$O/vhdl93.log"; echo "FAIL mp_vhdl: not VHDL-93"; exit 1; }
# shellcheck disable=SC2086
ghdl -a -C --std=08 --workdir="$O/w08" $F
ghdl --synth --std=08 --workdir="$O/w08" --out=verilog VotraxSound > "$O/VotraxSound.v" 2> "$O/synth.log"
if grep -v 'found RAM\|found ROM' "$O/synth.log" | grep -iE 'no driver|not assigned|undriven|latch|multiple'; then echo "FAIL mp_vhdl: see above"; exit 1; fi
sed -i -E 's/^module (VotraxSound|votraxsound)\b.*$/module VotraxSound #(parameter CLK_HZ = 50000000)/' "$O/VotraxSound.v"
