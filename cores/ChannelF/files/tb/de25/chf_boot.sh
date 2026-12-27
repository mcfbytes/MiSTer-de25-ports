#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs the console (chf_core as GHDL's netlist): the system ROMs, the picture, a button, the cartridge loader (de25/NOTES.md, "Checks").
# Needs chf_elab.sh's output, verilator 5, make and a C++ compiler. env: DE25_TB_OUT (default tb/out/de25)
# CHF_FAULT=rom | load | mask plants a fault in the netlist: each must end in FAILED.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}
[ -f "$O/chf_core_nl.v" ] || { echo "chf_boot.sh: run tb/de25/chf_elab.sh first" >&2; exit 2; }
F=${CHF_FAULT:-none}; B=$O/boot_$F; mkdir -p "$B"
python3 -I - "$O/chf_core_nl.v" "$B/dut.v" "$F" <<'PYEOF'
import re, sys
s, fault = open(sys.argv[1]).read(), sys.argv[3]
def sub(pat, new, count=0):
    global s
    s, n = re.subn(pat, new, s, count=count, flags=re.M)
    if not n: sys.exit('chf_boot.sh: the fault %s finds nothing to change' % fault)
if fault == 'rom': sub(r"^(\s*mem\[\d+\] = 8'b)[01]{8};", r'\g<1>00000000;')
elif fault == 'load': sub(r'^(\s*mem\[\w+\] <= )load_d;', r"\g<1>8'd0;")
elif fault == 'mask': sub(r'\.load_size\(\w+\)', ".load_size(16'hffff)")
elif fault != 'none': sys.exit('chf_boot.sh: no fault ' + fault)
open(sys.argv[2], 'w').write(s)
PYEOF
verilator --cc --exe --build -O2 -Wno-fatal -Wno-lint -Wno-style --x-assign 0 --x-initial 0 --top-module chf_core \
	--Mdir "$B/obj" -o boot "$B/dut.v" "$PWD/tb/de25/chf_boot.cpp" > "$B/build.log" 2>&1 || { tail -20 "$B/build.log"; exit 1; }
"$B/obj/boot"
