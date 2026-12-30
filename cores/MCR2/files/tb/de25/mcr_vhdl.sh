#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as one Verilog netlist: OUT/mcr1.v, the DE25 build's files (de25/files_de25.qip), or with UPSTREAM=1 upstream's.
# GHDL wants `entity work.X` where T80.vhd has `work.X` (Quartus takes both), so it reads copies. usage: tb/de25/mcr_vhdl.sh OUT [TOP]
set -eu
cd "$(dirname "$0")/../.."
O=$1; TOP=${2:-mcr1}; mkdir -p "$O/w" "$O/vhd"; O=$(cd "$O" && pwd)
F=$(sed -n 's/.*VHDL_FILE.*qip_path) \.\.\/\([^ ]*\) .*/\1/p; s/.*VHDL_FILE.*qip_path) \(rtl\/[^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
S="--std=93"
if [ -n "${UPSTREAM:-}" ]; then
	# upstream's mcr1, sound board and dpram; the T80 stays the copy (GHDL does not take line 614 as upstream has it).
	# Expressions in port maps are VHDL-2008 to GHDL
	S="--std=08 -frelaxed"
	F=$(echo "$F" | sed 's@^de25/rtl/\(mcr[a-z0-9_]*\)_a5\.vhd$@rtl/\1.vhd@')
	# dpram.vhd writes one memory on two clocks, which GHDL does not synthesise: its instances become a component here,
	# tb/de25/dpram_de10.sv, which has the same two processes
	python3 -B -I tb/de25/mcr_dpram_ref.py "$(echo "$F" | grep 'rtl/mcr[0-9a-z]*\.vhd$' | grep -v sound)" "$O/vhd/ref_top.vhd"
	F=$(echo "$F" | sed "s@^rtl/$TOP\.vhd\$@$O/vhd/ref_top.vhd@")
fi
L=
for f in $F; do
	sed -E 's/^([[:space:]]*[A-Za-z0-9_]+[[:space:]]*:[[:space:]]*)work\./\1entity work./' "$f" > "$O/vhd/x_$(basename "$f")"
	L="$L $O/vhd/x_$(basename "$f")"
done
# the project lists T80s before T80: import them all, then analyse in the order of use (in OUT: GHDL leaves files behind)
rm -f "$O"/w/*.cf
# shellcheck disable=SC2086
(cd "$O/w" && ghdl -i -C $S -fsynopsys -fexplicit --workdir="$O/w" $L && ghdl -m -C $S -fsynopsys -fexplicit --workdir="$O/w" "$TOP") \
	> "$O/vhdl.log" 2>&1 || { cat "$O/vhdl.log"; echo "FAIL mcr_vhdl: analysis"; exit 1; }
ghdl --synth $S -fsynopsys -fexplicit --workdir="$O/w" --out=verilog "$TOP" > "$O/$TOP.v" 2> "$O/synth.log" || { cat "$O/synth.log"; echo "FAIL mcr_vhdl: synthesis"; exit 1; }
if sed 's/^[^ ]*:[0-9]*:[0-9]*://' "$O/synth.log" | grep -iE 'no driver|not assigned|undriven|latch infer|infers? latch|multiple assign'; then echo "FAIL mcr_vhdl: see above"; exit 1; fi
