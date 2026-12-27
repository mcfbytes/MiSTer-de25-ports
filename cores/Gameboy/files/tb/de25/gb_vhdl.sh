#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as Verilog netlists by GHDL, for the benches: OUT/vhdl.v holds GBse, gbc_snd, gb_savestates,
# gb_statemanager and speedcontrol as de25/files_de25.qip lists them, OUT/speed_de10.v the DE10's speedcontrol.
# eReg_SavestateV, which the Verilog instantiates with parameters, is written by hand in tb/de25/gb_stubs.sv.
# usage: tb/de25/gb_vhdl.sh OUT   (needs GHDL 7: 5.0 writes a port named `do` that SystemVerilog refuses)   Set GB_FAST_REWIND=1 for short rewind periods in a simulation.
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/gb_vhdl.sh OUT}
V=$(ghdl --version | sed -n '1s/^GHDL \([0-9]*\).*/\1/p')
[ "${V:-0}" -ge 7 ] || { echo "gb_vhdl: FAIL: $(command -v ghdl) is GHDL ${V:-unknown}; version 7 is needed (the oss-cad-suite has it): put it first on PATH"; exit 2; }
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*qip_path) \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
if [ -n "${GB_FAST_REWIND:-}" ]; then
	sed -e 's/:= 10000000;/:= 400000;/' -e 's/:=  5000000;/:= 200000;/' rtl/gb_statemanager.vhd > "$O/ghdl/gb_statemanager.vhd"
	F=$(echo "$F" | sed "s#de25/../rtl/gb_statemanager.vhd#$O/ghdl/gb_statemanager.vhd#")
fi
G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
syn() { # OUT ENTITY [generics]
	f=$1 e=$2; shift 2
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog "$@" "$e" > "$O/$f.v" 2> "$O/$f.err" || { grep -A3 error "$O/$f.err"; echo "gb_vhdl: FAIL $e"; exit 1; }
}
syn GBse GBse; syn gbc_snd gbc_snd; syn gb_savestates gb_savestates; syn speedcontrol speedcontrol
syn gb_statemanager gb_statemanager -gSoftmap_SaveState_ADDR=58720256 -gSoftmap_Rewind_ADDR=33554432
# shellcheck disable=SC2086
ghdl -a $G rtl/speedcontrol.vhd
syn speed_de10 speedcontrol
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
out = []
for e in ('GBse', 'gbc_snd', 'gb_savestates', 'speedcontrol', 'gb_statemanager'):
    s = open('%s/%s.v' % (O, e)).read()
    names = re.findall(r'^module\s+(\S+)', s, re.M)
    if e not in names: sys.exit('gb_vhdl: no module %s' % e)
    for n in sorted(names, key=len, reverse=True):   # one netlist's submodules never meet another's
        if n != e: s = re.sub(r'(?<![\w.])' + re.escape(n) + r'(?!\w)', e + '__' + n, s)
    if e == 'gb_statemanager':   # gb.v sets the generics; the netlist has them built in
        s = re.sub(r'^module gb_statemanager\n', 'module gb_statemanager #(parameter Softmap_SaveState_ADDR = 0, Softmap_Rewind_ADDR = 0)\n', s, flags=re.M)
    out.append(s)
open(O + '/vhdl.v', 'w').write('\n'.join(out))
PYEOF
echo "gb_vhdl: $O/vhdl.v, $(grep -c '^module' "$O/vhdl.v") modules"
