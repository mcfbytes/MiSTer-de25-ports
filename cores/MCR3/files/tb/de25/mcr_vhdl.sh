#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as Verilog netlists: OUT/TOP.v, and OUT/steer.v for a core with steering_control. The DE25 build's files
# (de25/files_de25.qip), or with UPSTREAM=1 upstream's. The 68000 (fx68k, Verilog) stays an instance.
# GHDL wants `entity work.X` where T80.vhd has `work.X` (Quartus takes both), so it reads copies. usage: tb/de25/mcr_vhdl.sh OUT TOP
set -eu
cd "$(dirname "$0")/../.."
O=$1; TOP=$2; mkdir -p "$O/w" "$O/vhd"; O=$(cd "$O" && pwd)
F=$(sed -n 's/.*VHDL_FILE.*qip_path) \.\.\/\([^ ]*\) .*/\1/p; s/.*VHDL_FILE.*qip_path) \(rtl\/[^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
S="--std=93"
if [ -n "${UPSTREAM:-}" ]; then
	# upstream's files for the copies; the T80 stays the copy (GHDL does not take line 614 as upstream has it).
	# Expressions in port maps are VHDL-2008 to GHDL
	S="--std=08 -frelaxed"
	F=$(echo "$F" | sed -E '/T80/!{s@^de25/rtl/steering_control_rev_a5\.vhd$@rtl/steering_control.vhd@;s@^de25/rtl/([a-z0-9_]*)_a5\.vhd$@rtl/\1.vhd@;}')
	[ ! -f rtl/FX68K/fx68k.vhd ] || F="rtl/FX68K/fx68k.vhd $F"
	# dpram.vhd writes one memory on two clocks, which GHDL does not synthesise: its instances become a component here,
	# tb/de25/dpram_de10.sv, which has the same two processes
	python3 -B -I tb/de25/mcr_dpram_ref.py "rtl/$TOP.vhd" "$O/vhd/ref_top.vhd"
	F=$(echo "$F" | sed "s@^rtl/$TOP\.vhd\$@$O/vhd/ref_top.vhd@")
fi
L=
for f in $F; do
	[ -f "$f" ] || { echo "FAIL mcr_vhdl: no $f"; exit 1; }
	sed -E 's/^([[:space:]]*[A-Za-z0-9_]+[[:space:]]*:[[:space:]]*)work\./\1entity work./' "$f" > "$O/vhd/x_$(basename "$f")"
	L="$L $O/vhd/x_$(basename "$f")"
done
synth() {   # ENTITY OUTFILE [GENERIC]
	(cd "$O/w" && ghdl -m -C $S -fsynopsys -fexplicit --workdir="$O/w" "$1") > "$O/vhdl.log" 2>&1 || { cat "$O/vhdl.log"; echo "FAIL mcr_vhdl: analysis"; exit 1; }
	ghdl --synth $S -fsynopsys -fexplicit --workdir="$O/w" ${3:-} --out=verilog "$1" > "$2" 2> "$O/synth.log" || { cat "$O/synth.log"; echo "FAIL mcr_vhdl: synthesis"; exit 1; }
	if sed 's/^[^ ]*:[0-9]*:[0-9]*://' "$O/synth.log" | grep -iE 'no driver|not assigned|undriven|latch infer|infers? latch|multiple assign'; then echo "FAIL mcr_vhdl: see above"; exit 1; fi
}
# the project lists T80s before T80: import them all, then analyse in the order of use (in OUT: GHDL leaves files behind)
rm -f "$O"/w/*.cf
# shellcheck disable=SC2086
(cd "$O/w" && ghdl -i -C $S -fsynopsys -fexplicit --workdir="$O/w" $L) > "$O/vhdl.log" 2>&1 || { cat "$O/vhdl.log"; echo "FAIL mcr_vhdl: import"; exit 1; }
synth "$TOP" "$O/$TOP.v"
: > "$O/steer.v"
case " $F" in
*steering_control_rev_a5*) synth steering_control_rev "$O/steer.v" ;;
*steering_control*)
	synth steering_control "$O/steer0.v" "-ggas_reverse='0'"; synth steering_control "$O/steer1.v" "-ggas_reverse='1'"
	# Verilog sets the generic: one module with that parameter around the two netlists
	{ sed 's/^module steering_control\b.*/module steering_control_0/' "$O/steer0.v"; sed 's/^module steering_control\b.*/module steering_control_1/' "$O/steer1.v"
	cat <<'V'
module steering_control #(parameter gas_reverse = 0) (input clk, reset, vsync, gas_plus, gas_minus, steering_plus, steering_minus, output [7:0] steering, gas);
wire [7:0] s0, s1, g0, g1;
steering_control_0 u0(.clk(clk), .reset(reset), .vsync(vsync), .gas_plus(gas_plus), .gas_minus(gas_minus), .steering_plus(steering_plus), .steering_minus(steering_minus), .steering(s0), .gas(g0));
steering_control_1 u1(.clk(clk), .reset(reset), .vsync(vsync), .gas_plus(gas_plus), .gas_minus(gas_minus), .steering_plus(steering_plus), .steering_minus(steering_minus), .steering(s1), .gas(g1));
assign steering = gas_reverse ? s1 : s0, gas = gas_reverse ? g1 : g0;
endmodule
V
	} > "$O/steer.v" ;;
esac
