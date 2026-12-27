#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it, analysed and elaborated by GHDL from the list in de25/files_de25.qip.
# With `netlist FILE`, also writes `cv_console` and `sviKeyboard` as Verilog for the whole-core lint (svi_lint.sh); the
# Verilog parts they hold (CPU, PSG, PPI) stay instances, with the names spelled as in the Verilog source.
# GHDL runs without --latches, so an inferred latch is an error; any warning of the synthesis fails too.
# usage: tb/de25/svi_ghdl.sh [netlist FILE]   env: DE25_TB_OUT; SVI_VHDL_DIR, a directory whose *.vhd replace the list
#        (svi_lock.sh: upstream's text, planted faults); ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "svi_ghdl.sh: needs ghdl on PATH"; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/svi_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/^set_global_assignment.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
[ -z "${SVI_VHDL_DIR:-}" ] || files=$(ls "$SVI_VHDL_DIR"/*.vhd)
mkdir "$out/s"
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"; done
if grep -n ': *work\.[A-Za-z0-9_]* *$' "$out"/s/*.vhd; then echo "FAIL: an instance without entity or component"; exit 1; fi
# the order is Quartus's own to find; here passes until nothing is left
todo=$(ls "$out"/s/*.vhd)
while [ -n "$todo" ]; do
	left=
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: svi_ghdl"; exit 1; }
	todo=$left
done
for e in cv_console sviKeyboard; do
	(cd "$out" && ghdl -e $F $e) > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: svi_ghdl, elaboration of $e"; exit 1; }
done
if [ "${1:-}" = netlist ]; then
	: > "$2"
	for e in cv_console sviKeyboard; do
		ghdl --synth $F --out=verilog $e >> "$2" 2> "$out/n.log" || { grep error "$out/n.log" | head; echo "FAILED: svi_ghdl, netlist of $e"; exit 1; }
		if grep -i 'warning\|latch' "$out/n.log" | sed "s#$out/s/##" | sort -u |
			grep -v 'default configuration of cv_console\|of component "\(t80sv_T80pa\|jt49_bus\|jt8255\)" is not bound'; then   # Verilog modules
			echo "FAILED: svi_ghdl, warnings in the netlist of $e"; exit 1; fi
	done
	python3 -I - "$2" <<'EOP'
import re, sys
t = open(sys.argv[1]).read()
def respell(m, names):   # .port( and .PARAM( in one instance
    return re.sub(r'\.(\w+)(\s*\()', lambda p: '.' + names.get(p.group(1).lower(), p.group(1)) + p.group(2), m)
for mod, src in (('t80sv_T80pa', 'rtl/t80sv/t80sv_all.sv'), ('jt49_bus', 'rtl/Jt49/jt49_bus.v'), ('jt8255', 'rtl/jt8255.v')):
    s = re.sub(r'//.*|/\*.*?\*/', '', open(src).read())
    s = re.search(r'\bmodule\s+%s\b(.*?)\)\s*;' % mod, s, re.S).group(1)   # its header: parameters and ports
    names = {n.lower(): n for n in re.findall(r'\b[A-Za-z_]\w*\b', s)}
    t, n = re.subn(r'(?im)^\s*%s\b[^;]*;' % mod, lambda m: respell(re.sub('(?i)' + mod, mod, m.group(0), count=1), names), t)
    if n != 1: sys.exit('FAIL: %d instances of %s in the netlist, wanted 1' % (n, mod))
t, n = re.subn(r'(?i)\bmodule\s+svikeyboard\b', 'module sviKeyboard', t)
if n != 1: sys.exit('FAIL: no module sviKeyboard in the netlist')
# read as Verilog 2005 wherever it goes
open(sys.argv[1], 'w').write('`begin_keywords "1364-2005"\n' + t + '\n`end_keywords\n')
EOP
fi
echo "PASSED: svi_ghdl, $(echo "$files" | wc -w) files"
