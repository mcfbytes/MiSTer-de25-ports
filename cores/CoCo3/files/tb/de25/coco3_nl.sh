#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as GHDL's Verilog netlists, with the ports spelt as the VHDL files spell them, for coco3_lint.sh and
# coco3_lock.sh.   usage: tb/de25/coco3_nl.sh DIR de25|de10     writes DIR/UNIT.v05 and, for slang, DIR/UNIT_y.v
set -eu
cd "$(dirname "$0")/../.."
O=$1; units="COCO_ROM_CART COCO_ROM_32K COCO_ROM_8K COCO_ROM_16 coco3_Char_ROM ovo"
files="rtl/rom/coco_rom_cart.vhd rtl/rom/coco_rom_32K.vhd rtl/rom/coco_rom_8K.vhd rtl/rom/coco_rom_16.vhd rtl/rom/coco3_char_rom.vhd"
case $2 in
de25) files="$files de25/rtl/OVO_a5.vhd";;
de10) units="$units COCO_VID_RAM_BUF"; files="$files $O/OVO.vhd rtl/sram/coco_vid_ram_buf.vhd"
	# GHDL's synthesis refuses the slice whose bounds move: as five bits, as in the port. coco3_ghdl.sh simulates upstream's
	sed 's/^ *char_v:=vin_v((hcpt\/8)\*5 TO (hcpt\/8)\*5+4);/FOR i IN 0 TO 4 LOOP char_v(4-i):=vin_v(((hcpt\/8) MOD 32)*5+i); END LOOP;/' rtl/OVO.vhd > "$O/OVO.vhd"
	[ "$(diff rtl/OVO.vhd "$O/OVO.vhd" | grep -c '^>')" = 1 ] || { echo "FAILED: coco3_nl, OVO.vhd has changed"; exit 1; };;
*) echo "coco3_nl: de25 or de10" >&2; exit 2;;
esac
# the generics of the one instance, in rtl/coco3fpga.sv
grep -q '^ovo #(.COLS(32), .LINES(23)) ' rtl/coco3fpga.sv || { echo "FAILED: coco3_nl, the overlay's size has changed"; exit 1; }
set -- $files
for u in $units; do
	rm -rf "$O/ghdl_$u"; mkdir -p "$O/ghdl_$u"; g=; [ $u = ovo ] && g="-gCOLS=32 -gLINES=23"
	# shellcheck disable=SC2086
	ghdl --synth --std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir="$O/ghdl_$u" --out=verilog $g "$1" -e "$u" \
		> "$O/$u.nl" 2> "$O/$u.err" && [ -s "$O/$u.nl" ] ||
		{ echo "FAILED: coco3_nl, ghdl $u"; grep -A3 'error' "$O/$u.err" | head -30; exit 1; }
	python3 -B -I - "$O" "$u" "$1" <<'PYEOF'
import re, sys
O, unit, f = sys.argv[1:]
ent = re.search(r'(?is)^entity\s+%s\s+is(.*?)^end' % unit, open(f, encoding='latin-1').read(), re.M).group(1)
ports = re.findall(r'(?im)^\s*(\w+)\s*:\s*(?:in|out)\b', re.sub(r'--.*', '', ent))
t = open('%s/%s.nl' % (O, unit)).read()
m = re.search(r'(?ims)^module\s+\\?%s\b.*?^endmodule' % unit, t)
if not m: sys.exit('FAILED: coco3_nl, no module %s in its netlist' % unit)
b = re.sub(r'(?i)^module\s+\S+', 'module ' + unit + (' #(parameter COLS = 32, LINES = 23)' if unit == 'ovo' else ''), m.group(0))
for p in ports:
    b = re.sub(r'(?i)(?<![\w.\\])%s(?!\w)' % p, p, b)
t = t[:m.start()] + b + t[m.end():]
# GHDL 7's `\a.b ` is the name yosys-slang makes when it flattens
t = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', t)
open('%s/%s.v05' % (O, unit), 'w').write(t)
open('%s/%s_y.v' % (O, unit), 'w').write('`begin_keywords "1364-2005"\n' + t + '\n`end_keywords\n')
PYEOF
	shift
done
