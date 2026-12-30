#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (the four entities emu instantiates) as one Verilog netlist by GHDL, robotron.v; the Verilog CPU stays a
# black box. usage: robotron_vhdl.sh OUTDIR
# env: UPSTREAM=1 takes the DE10's list (files.qip) instead of de25/files_de25.qip's
set -eu
cd "$(dirname "$0")/../.."
O=$1; rm -rf "$O/w"; mkdir -p "$O/w"
if [ -n "${UPSTREAM:-}" ]; then
	# upstream's dpram.vhd by the reference with the same two ports
	F=$(sed -n 's/.*VHDL_FILE \(rtl\/[^ \r]*\).*/\1/p' files.qip | sed 's@^rtl/dpram.vhd$@tb/de25/robotron_dpram_ref.vhd@')
	V=08                 # upstream has expressions in port maps, which VHDL-93 does not allow
	python3 -I tb/de25/robotron_copies.py --ghdl-upstream "$O/hc55564.vhd"
	F=$(echo "$F" | sed "s@^rtl/hc55564.vhd\$@$O/hc55564.vhd@")
else
	F=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
	V=93c
fi
# GHDL only, both sides, in scratch copies: its synthesis has no std_match for an `unsigned`, so it gets a std_logic_vector.
mkdir -p "$O/src"; L=
for f in $F; do
	sed -e 's/std_match(video_address(5 downto 0),/std_match(std_logic_vector(video_address(5 downto 0)),/' "$f" > "$O/src/${f##*/}"; L="$L $O/src/${f##*/}"
done
grep -q 'std_match(std_logic_vector' "$O"/src/williams_cpu*.vhd || { echo "FAIL robotron_vhdl: the edit for GHDL matches nothing"; exit 1; }
F=$L
# as Quartus 17 reads it: the Synopsys packages, the explicit operator winning
G="--std=$V -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir=$O/w"
# GHDL leaves object files and binaries in the current directory, so it runs in OUTDIR
L=; for f in $F; do case $f in /*) L="$L $f";; *) L="$L $PWD/$f";; esac; done; F=$L
O=$(cd "$O" && pwd); G="--std=$V -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir=$O/w"; R=$PWD; cd "$O"
# shellcheck disable=SC2086
ghdl -i $G $F > "$O/analyse.log" 2>&1 || { cat "$O/analyse.log"; echo "FAIL robotron_vhdl: import"; exit 1; }
: > "$O/synth.log"
for e in williams_soc williams_rom williams_ram williams_audio; do
	# shellcheck disable=SC2086
	ghdl -m $G $e >> "$O/analyse.log" 2>&1 || { cat "$O/analyse.log"; echo "FAIL robotron_vhdl: analysis of $e"; exit 1; }
	# shellcheck disable=SC2086
	ghdl --synth $G --out=verilog $e > "$O/$e.v" 2>> "$O/synth.log" || { cat "$O/synth.log"; echo "FAIL robotron_vhdl: synthesis of $e"; exit 1; }
done
cd "$R"
# a module that two of them hold is written once
python3 -I - "$O" <<'PYEOF'
import re, sys
seen, out = {}, []
for e in ('williams_soc', 'williams_rom', 'williams_ram', 'williams_audio'):
    t = open('%s/%s.v' % (sys.argv[1], e)).read()
    for m in re.finditer(r'^module\s+(\S+?)\b.*?^endmodule[^\n]*\n', t, re.M | re.S):
        n, body = m.group(1), m.group(0)
        if n not in seen:
            seen[n] = body; out.append(body)
        elif seen[n] != body:
            sys.exit('FAIL robotron_vhdl: two different modules called ' + n)
open(sys.argv[1] + '/robotron.v', 'w').write('\n'.join(out))
PYEOF
if sed 's/^[^ :]*\///' "$O/synth.log" | grep -v 'found R[AO]M' | grep -iE 'no driver|not assigned|no assignment|undriven|latch|multiple'; then
	echo "FAIL robotron_vhdl: see above"; exit 1
fi
