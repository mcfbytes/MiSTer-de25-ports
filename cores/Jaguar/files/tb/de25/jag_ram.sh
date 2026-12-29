#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/jag_ram_a5.sv and jag_roms_a5.sv against the DE10 text it replaces, on Quartus's altsyncram model. In one run an array
# read of the word written on that clock gives X, so an answer that rests on the M20K's own behaviour fails. Two planted
# faults must fail. usage: tb/de25/jag_ram.sh ALTERA_MF_V   (Quartus's simulation library, not in this repository)
# env: DE25_TB_OUT (default tb/out/de25), JAG_RAM_N (clocks, default 60000). Needs Icarus Verilog >= 12.
set -eu
trap 'rm -f rtl/gdbios/*.ver' EXIT   # altera_mf writes them beside the .mif files
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/jag_ram.sh ALTERA_MF_V}
O=${DE25_TB_OUT:-tb/out/de25}/jag_ram; mkdir -p "$O"
for m in jaguar_common/rd64x32 jaguar_common/aba032a Tom/ab8016a Tom/ab8616a; do
	b=${m##*/}; tr -d '\r' < "rtl/$m.v" | sed "s/^module _$b/module ref_$b/; s/\(intended_device_family = \)\"[^\"]*\"/\1\"Cyclone V\"/" > "$O/ref_$b.v"
	grep -q "^module ref_$b" "$O/ref_$b.v" || { echo "FAIL jag_ram: rtl/$m.v has no module _$b"; exit 1; }
done
# the ROMs: upstream's text, the initial block and r_z moved so that Icarus finds each name declared above its use
python3 -I tb/de25/jag_roms.py --check
python3 -I - "$O" <<'PYEOF'
import re, sys
for f in ('Tom/ra8008a', 'Tom/ra8008b', 'Tom/ra8008c', 'jaguar_common/ra6032a', 'Jerry/raa016a'):
    s = open('rtl/%s.v' % f, newline='').read().replace('\r', '')
    m = re.search(r'\ninitial begin\n.*?\nend\n', s, re.S)
    s = re.sub(r'\$display\([^;]*;', ';', s[:m.start()] + '\n' + s[m.end():]).replace('module _ra', 'module ref_ra', 1)
    r = re.search(r'\nreg\s*\[7:0\]\s*r_z\b[^;]*;', s)
    if r:
        s = s[:r.start()] + s[r.end():]
        h = s.index(');') + 2
        s = s[:h] + r.group(0) + s[h:]
    k = s.rindex('endmodule')
    open('%s/ref_%s.v' % (sys.argv[1], f.split('/')[1]), 'w').write(s[:k] + m.group(0) + s[k:])
PYEOF
run() {   # NAME RAM_FILE
	iverilog -g2012 -DJAG_A5_RDW_X -o "$O/$1.vvp" -s jag_ram_tb tb/de25/jag_ram_tb.sv "$2" de25/rtl/jag_roms_a5.sv "$O"/ref_*.v "$mf" > "$O/$1.build" 2>&1 ||
		{ echo "FAIL jag_ram: $1 does not build"; grep -i error "$O/$1.build" | head; exit 1; }
	vvp -n "$O/$1.vvp" "+N=${JAG_RAM_N:-60000}" > "$O/$1.log" 2>&1 || true
}
run clean de25/rtl/jag_ram_a5.sv
grep -v 'VCD\|finish' "$O/clean.log"
grep -q '^jag_ram: PASS' "$O/clean.log" || exit 1
fault() {   # NAME SED
	sed "$2" de25/rtl/jag_ram_a5.sv > "$O/$1.sv"
	if cmp -s "$O/$1.sv" de25/rtl/jag_ram_a5.sv; then echo "FAIL jag_ram: fault $1 changes nothing"; exit 1; fi
	JAG_RAM_N=10000 run "$1" "$O/$1.sv"
	if grep -q '^jag_ram: FAIL' "$O/$1.log"; then echo "fault $1: caught"; else echo "FAIL jag_ram: fault $1 passes"; exit 1; fi
}
fault no_forward 's/fwd_a <= we_a | (pb_we & (pb_a == aa)) | (pa_we & (pa_a == aa));/fwd_a <= we_a;/'
fault a_wins 's/ & ~((aa == ab) & we_b);/;/'
