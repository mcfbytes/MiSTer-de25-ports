#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it: GHDL analyses the files of de25/files_de25.qip in their order and elaborates
# `trs80`. With `netlist OUT [TRS80_VHD]` it also writes `trs80` as Verilog, from another text of trs80_a5.vhd if one is named.
# The Verilog modules stay black boxes; GHDL may write their ports and generics in lower case, so they get the headers' spelling.
# usage: tb/de25/trs80_ghdl.sh [netlist OUT [TRS80_VHD]]   (needs GHDL 4)   env: DE25_TB_OUT (default tb/out/de25);
#        TRS80_VHD_DIR, a directory whose files replace those of the same name (trs80_lock.sh)
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "trs80_ghdl: DID NOT RUN, needs ghdl"; exit 2; }
python3 -I -B tb/de25/t80_vhdl.py && python3 -I -B tb/de25/trs80_vhdl.py
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
W=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ghdl.XXXXXX"); trap 'rm -rf "$W"' EXIT
F="--std=08 -frelaxed -fsynopsys -fexplicit --workdir=$W"
files=$(sed -n 's/^set_global_assignment -name VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$files" | wc -w)" = 9 ] || { echo "trs80_ghdl: FAIL, not nine VHDL files: $files"; exit 1; }
for f in $files; do
	[ "$f" != de25/rtl/trs80_a5.vhd ] || f=${3:-$f}
	[ -z "${TRS80_VHD_DIR:-}" ] || [ ! -f "$TRS80_VHD_DIR/$(basename "$f")" ] || f=$TRS80_VHD_DIR/$(basename "$f")
	LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$W/$(basename "$f")"          # comments may hold other bytes
	# shellcheck disable=SC2086
	ghdl -a $F "$W/$(basename "$f")" > "$W/log" 2>&1 || { echo "$f"; head -20 "$W/log"; echo "trs80_ghdl: FAIL"; exit 1; }
done
# shellcheck disable=SC2086
ghdl --synth $F --latches --out=verilog trs80 > "$W/nl.v" 2> "$W/log" || { grep -A3 error "$W/log"; echo "trs80_ghdl: FAIL, elaboration"; exit 1; }
grep -i latch "$W/log" || :
if [ "${1:-}" = netlist ]; then
	python3 -I - "$W/nl.v" "${2:?usage: trs80_ghdl.sh netlist OUT}" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
BOX = {'dpram': 'de25/rtl/dpram_a5.sv', 'a5_spram_sz': 'de25/rtl/ram_a5.sv', 'keyboard': 'rtl/keyboard.sv', 'ym2149': 'rtl/ym2149.sv',
       'z80_regset': 'rtl/z80_regset.sv', 'fdc1771': 'rtl/fdc1771/fdc1771.sv', 'ddram': 'rtl/ddram.sv'}
for m, f in BOX.items():
    s = re.sub(r'//[^\n]*', '', open(f).read())
    s = re.search(r'\bmodule\s+%s\b.*?\bendmodule' % m, s, re.S).group(0)
    names = {x.lower(): x for x in re.findall(r'[A-Za-z_]\w*', s)}
    names.update({x.lower(): x for x in re.findall(r'(?:input|output|inout|parameter)\b[^,;)=]*?\b(\w+)\s*(?=[,;)=\n])', s)})
    n = 0
    def fix(i):
        global n
        n += 1
        return re.sub(r'\.\\?(\w+) ?(?=\()', lambda p: '.' + names.get(p.group(1).lower(), p.group(1)), i.group(0))
    t = re.sub(r'(?mis)^\s*%s\s+(?:#\s*\(.*?\)\s*)?\\?\w+\s*\(.*?\);' % m, fix, t)
    if not n: sys.exit('trs80_ghdl: FAIL, no instance of %s in the netlist' % m)
# registers without an initial value start at 0, as the device powers up
t = re.sub(r'(?m)^( *reg +(?:\[[^]]+\] +)?[A-Za-z_]\w*) *;', r'\1 = 0;', t)
h = re.search(r'(?mi)^module trs80\b(.*?)\);', t, re.S)
nl = {x.lower(): (e + x + ' ' if e else x) for e, x in re.findall(r'(?:input|output)\s+(?:wire\s+)?(?:\[[^]]*\]\s*)?(\\?)(\w+)', h.group(1))}
t = t[:h.start()] + re.sub(r'(?i)^module trs80\b', 'module trs80_nl', h.group(0)) + t[h.end():]
ent = re.search(r'(?is)entity trs80 is(.*?)end trs80;', re.sub(r'--[^\n]*', '', open('de25/rtl/trs80_a5.vhd').read())).group(1)
p = re.findall(r'(?i)(\w+)\s*:\s*(in|out|buffer)\s+std_logic(?:_vector\s*\(\s*(\d+)\s+downto\s+0\s*\))?', ent)
if sorted(x.lower() for x, _, _ in p) != sorted(nl): sys.exit('trs80_ghdl: FAIL, the netlist has other ports than the entity')
t += 'module trs80 (\n' + ',\n'.join('\t%sput wire %s%s' % ('in' if d.lower() == 'in' else 'out', '[%s:0] ' % w if w else '', x) for x, d, w in p)
t += '\n);\ntrs80_nl nl (\n' + ',\n'.join('\t.%s(%s)' % (nl[x.lower()], x) for x, _, _ in p) + '\n);\nendmodule\n'
# GHDL 7 writes record fields as `\a.b `, the names yosys gives to flattened parts
t = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', t)
# a netlist is Verilog-2005: `break`, `do` and the like are names there
open(sys.argv[2], 'w').write('`begin_keywords "1364-2005"\n' + t + '`end_keywords\n')
PYEOF
fi
echo "trs80_ghdl: PASS"
