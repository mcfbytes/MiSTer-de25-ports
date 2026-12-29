#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) as one Verilog netlist for the benches: OUT/core.v with
# BALLY and dpram (addr_width 13, the only shape Astrocade.sv uses). a5_spram_sz (de25/rtl/ram_a5.sv) stays an instance.
# The bench copy of bram_a5.vhd leaves out a5_spram_sz's two string generics, whose defaults are what the core passes.
# usage: tb/de25/astrocade_vhdl.sh OUT   (needs GHDL)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/astrocade_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
python3 -I - "$O/ghdl/bram_a5.vhd" <<'PYEOF'
import sys
t = open('de25/rtl/bram_a5.vhd').read()
for a, b in (('numwords : integer; mem_init_file : string; mem_name : string)', 'numwords : integer)'),
             ('(addr_width, data_width, 2**addr_width, mem_init_file, mem_name)', '(addr_width, data_width, 2**addr_width)')):
    assert t.count(a) == 1, a
    t = t.replace(a, b)
open(sys.argv[1], 'w').write(t)
PYEOF
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/\1/p' de25/files_de25.qip |
	sed -e "s#^rtl/bram_a5.vhd\$#$O/ghdl/bram_a5.vhd#" -e '/^\//!s#^#de25/#')
G="--std=08 -frelaxed -fsynopsys -fexplicit --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
syn() { # UNIT FILE GENERICS
	# shellcheck disable=SC2086
	ghdl --synth $G --out=verilog $3 "$1" > "$O/$2" 2> "$O/$2.err" && [ -s "$O/$2" ] ||
		{ grep -A3 error "$O/$2.err"; echo "astrocade_vhdl: FAIL $1"; exit 1; }
}
syn bally bally.v ''
syn dpram dpram.v '-gaddr_width=13 -gdata_width=8'
sed -i -E 's/^module bally$/module BALLY/I' "$O/bally.v"
sed -i -E 's/^module dpram$/module dpram #(parameter addr_width = 13)/' "$O/dpram.v"
# registers without a VHDL initial value start at 0, as the device powers up (ALLOW_POWER_UP_DONT_CARE OFF); don't-cares are 0
sed -i -E -e 's/^( *reg +(\[[^]]+\] +)?[A-Za-z_][A-Za-z0-9_]*) *;/\1 = 0;/' -e "s/([0-9]+)'b[Xx]\\b/\\1'b0/g" "$O/bally.v" "$O/dpram.v"
cat "$O/bally.v" "$O/dpram.v" > "$O/core.v"
for m in 'BALLY$' 'dpram #'; do grep -q "^module $m" "$O/core.v" || { echo "astrocade_vhdl: FAIL no module $m"; exit 1; }; done
echo "astrocade_vhdl: $O/core.v $(wc -l < "$O/core.v") lines"
