#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Z80 as de25/files_de25.qip lists it: legal VHDL-93, the version Quartus reads it with, then T80pa_a5 as a Verilog netlist in OUTDIR.
# With UPSTREAM=1 the DE10's T80pa instead, its Z80 under names that begin with up_.
# usage: tb/de25/frontline_vhdl.sh OUTDIR   (GHDL)
set -eu
cd "$(dirname "$0")/../.."
O=$1; T=T80pa_a5; mkdir -p "$O"
F=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
[ -z "${UPSTREAM:-}" ] || { T=T80pa; F=$(echo "$F" | sed 's@de25/rtl/T80pa_a5@modules/cpu-t80/T80pa@'); }
[ -z "${A5FILE:-}" ] || F=$(echo "$F" | sed "s@de25/rtl/T80pa_a5.vhd@$A5FILE@")      # a planted fault
mkdir -p "$O/w93" "$O/w08"
# shellcheck disable=SC2086
ghdl -a -C -fsynopsys -fexplicit -Wno-hide --std=93 --workdir="$O/w93" $F && ghdl -a -C -fsynopsys -fexplicit -Wno-hide --std=08 -frelaxed --workdir="$O/w08" $F &&
	ghdl --synth -fsynopsys -fexplicit --std=08 -frelaxed --workdir="$O/w08" --out=verilog $T > "$O/$T.v" 2> "$O/synth.log" ||
	{ tail -5 "$O/synth.log"; echo "FAIL frontline_vhdl: the Z80"; exit 1; }
if grep -iE 'no driver|not assigned|undriven|latch|multiple' "$O/synth.log"; then echo "FAIL frontline_vhdl: see above"; exit 1; fi
python3 -I - "$O/$T.v" "$T" "${UPSTREAM:+up_}" <<'PYEOF'
import re, sys
f, top, pre = sys.argv[1:]
t = open(f).read()
for n in sorted(set(re.findall(r'^module (\w+)', t, re.M)), key=len, reverse=True):
    t = re.sub(r'\b%s\b' % n, pre + (top if n.lower() == top.lower() else n), t)
open(f, 'w').write(t)
PYEOF
