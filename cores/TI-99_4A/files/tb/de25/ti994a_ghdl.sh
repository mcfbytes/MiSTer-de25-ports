#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it, analysed and elaborated by GHDL from the list in de25/files_de25.qip.
# With `netlist FILE`, also writes `ep994a` as Verilog for the whole-core lint (ti994a_lint.sh); the Verilog parts it holds
# (floppy controller, TIPI, multiplier, RAM block) stay instances, with the names spelled as in the Verilog source.
# usage: tb/de25/ti994a_ghdl.sh [netlist FILE]   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "ti994a_ghdl.sh: needs ghdl on PATH"; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ti994a_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/^set_global_assignment.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"; done
if grep -n ': *work\.[A-Za-z0-9_]* *$' "$out"/s/*.vhd; then echo "FAIL: an instance without entity or component"; exit 1; fi
# the order is Quartus's own to find; here passes until nothing is left
todo=$(ls "$out"/s/*.vhd)
while [ -n "$todo" ]; do
	left=
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: ti994a_ghdl"; exit 1; }
	todo=$left
done
for e in ep994a; do
	(cd "$out" && ghdl -e $F $e) > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: ti994a_ghdl, elaboration of $e"; exit 1; }
done
# no latch: without --latches GHDL refuses one. tms5220 sets int_n_o, open in its parent, in the reset only
mkdir "$out/l"
sed 's/^\([ \t]*\)int_n_o <= .0.; *--not implemented/\1--/; s/^ce512  *<= /int_n_o <= \x270\x27;\n&/' \
	"$out/s/tms5220_a5.vhd" > "$out/l/tms5220_a5.vhd"
[ "$(grep -c '^int_n_o <= .0.;' "$out/l/tms5220_a5.vhd")" = 1 ] || { echo "FAILED: ti994a_ghdl, tms5220_a5.vhd reads differently"; exit 1; }
L="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out/l"
lat=$(for f in $files; do f=$(basename "$f"); [ "$f" = tms5220_a5.vhd ] && echo "$out/l/$f" || echo "$out/s/$f"; done)
# shellcheck disable=SC2086
for n in 1 2 3 4 5 6 7 8; do ok=1; for f in $lat; do ghdl -a $L "$f" > "$out/l.log" 2>&1 || ok=0; done; [ $ok = 0 ] || break; done
[ $ok = 1 ] || { head -5 "$out/l.log"; echo "FAILED: ti994a_ghdl, analysis for the latch check"; exit 1; }
# shellcheck disable=SC2086
ghdl --synth $L --out=none ep994a > "$out/l.log" 2>&1 || { grep error "$out/l.log" | head; echo "FAILED: ti994a_ghdl, a latch or worse in ep994a"; exit 1; }
if [ "${1:-}" = netlist ]; then
	: > "$2"
	for e in ep994a; do
		ghdl --synth $F --latches --out=verilog $e >> "$2" 2> "$out/n.log" || { grep error "$out/n.log" | head; echo "FAILED: ti994a_ghdl, netlist of $e"; exit 1; }
	done
	python3 -I - "$2" <<'EOP'
import re, sys
t = open(sys.argv[1]).read()
def respell(m, names):   # .port( and .PARAM( in one instance
    return re.sub(r'\.(\w+)(\s*\()', lambda p: '.' + names.get(p.group(1).lower(), p.group(1)) + p.group(2), m)
for mod, src in (('fdc1772', 'rtl/fdc1772/fdc1772.sv'), ('tipi_top', 'rtl/tipi/tipi_top.v'), ('multiplier', 'rtl/multiplier.v'),
                 ('a5_spram_sz', 'de25/rtl/ram_a5.sv')):
    s = re.sub(r'//.*|/\*.*?\*/', '', open(src).read())
    s = re.search(r'\bmodule\s+%s\b(.*?)\bendmodule' % mod, s, re.S).group(1)
    head = s[:re.search(r'\)\s*;', s).start()]          # the ports; and the parameters, some declared after the header
    names = {n.lower(): n for n in re.findall(r'\b[A-Za-z_]\w*\b', head) + re.findall(r'\bparameter\s+(\w+)', s)}
    t, n = re.subn(r'(?im)^\s*%s\b[^;]*;' % mod, lambda m: respell(re.sub('(?i)' + mod, mod, m.group(0), count=1), names), t)
    if n != 1: sys.exit('FAIL: %d instances of %s in the netlist, wanted 1' % (n, mod))
# the ports of ep994a itself, as Ti994a.sv spells them
e = re.sub(r'--.*', '', open('de25/rtl/ep994a_a5.vhd', encoding='latin-1').read())
for n in re.findall(r'(?m)^\s*(\w+)\s*:\s*(?:in|out)\b', re.search(r'(?is)entity ep994a is(.*?)end ', e).group(1)):
    if n != n.lower(): t = re.sub(r'(?i)(?<![.\w])%s\b' % n, n, t)
open(sys.argv[1], 'w').write(t)
EOP
fi
echo "PASSED: ti994a_ghdl, $(echo "$files" | wc -w) files"
