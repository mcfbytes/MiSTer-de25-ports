#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own simulation (verilator/, 59 tests against verilator/tests/expected/) of the DE25-Nano text: MISTER_DE25,
# mctrl_a5.vhd, sharpmz_ram_a5.*, wd1793_dpram_a5.sv and tape_ddr_a5.sv in place of upstream's files. It works in a copy.
# usage: tb/de25/sharpmz_regress.sh [upstream] [build]   (upstream: the unmodified text, for comparison; build: no tests)
#        tb/de25/sharpmz_regress.sh netlist DIR          (only the VHDL, as DIR/sharpmz.v)
# env: DE25_TB_OUT, QUICK, JOBS (tests at a time, default all), TESTS (a regular expression of names); FAULT (lines of "file|sed
# script" for the copy); ghdl, verilator, make, python3 and perl on PATH
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
TB=$PWD/tb/de25
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/sharpmz_regress${1:+_$1}; rm -rf "$O"; mkdir -p "$O"
cp -r SharpMZ.sv rtl tools verilator de25 "$O"
# the RAM contents are read by a path from the project directory
ln -s ../de25 "$O/verilator/de25"
[ "${1:-}" != netlist ] || want=$(cd "$2" && pwd)
cd "$O/verilator"
# GHDL 7 writes other names than the GHDL 5 that sim.v was made for
python3 -I - "$TB" <<'EOP'
import sys
t = open('Makefile').read()
a = '--out=verilog sharpmz > $@.tmp\n'
assert t.count(a) == 1
open('Makefile', 'w').write(t.replace(a, a + '\tpython3 -I %s/sharpmz_nl.py $@.tmp\n' % sys.argv[1]))
EOP
run() {
	if [ "${1:-}" = build ]; then make headless; exit; fi
	make headless > build.log 2>&1 || { tail -20 build.log; echo "FAILED: sharpmz_regress, the build"; exit 1; }
	# a stand-in for the simulator takes a place of JOBS, and leaves out what TESTS does not name
	n=${JOBS:-64}; mkdir -p slots
	cat > sim.sh <<-EOS
	#!/bin/bash
	t=\$(readlink /proc/self/fd/2); t=\$(basename "\${t%.log}")
	[[ -z "${TESTS:-}" || \$t =~ ^(${TESTS:-})\$ ]] || exit 0
	while :; do for i in \$(seq $n); do exec 9> slots/\$i; flock -n 9 && exec ./obj_dir_headless/Vtop "\$@"; done; sleep 0.\$((RANDOM % 9 + 1)); done
	EOS
	chmod +x sim.sh; r=0
	BIN=./sim.sh ./run_tests.sh > tests.log 2>&1 || r=$?
	if [ -n "${TESTS:-}" ]; then
		awk -v t="^(PASS|FAIL) (${TESTS:-})( |\$)" '/^(PASS|FAIL) /{p = $0 ~ t} p' tests.log
		r=0; grep -qE "^FAIL (${TESTS:-})( |\$)" tests.log && r=1
		grep -qE "^PASS (${TESTS:-})( |\$)" tests.log || r=1
	else cat tests.log; fi
	[ $r = 0 ] && echo "PASSED: sharpmz_regress $what, $(grep -cE "^PASS (${TESTS:-.*})( |\$)" tests.log) tests" || { echo "FAILED: sharpmz_regress $what"; exit 1; }
}
what="MISTER_DE25"
if [ -n "${FAULT:-}" ]; then printf '%s\n' "$FAULT" > faults.txt; while IFS= read -r x; do
	f=../${x%%|*}; sed -E "${x#*|}" "$f" > fault.txt
	if cmp -s fault.txt "$f"; then echo "NO FAULT: the script changes nothing in $f"; exit 1; fi
	cp fault.txt "$f"
done < faults.txt; fi
if [ "${1:-}" = upstream ]; then what=upstream; shift; run "$@"; exit; fi
# upstream's lists with the port's files put in
python3 -I - <<'EOP'
import re
t = open('Makefile').read()
def rep(a, b):
    global t
    assert t.count(a) == 1, a
    t = t.replace(a, b)
rep('$(RTL)/mctrl.vhd', '../de25/rtl/mctrl_a5.vhd ../de25/rtl/sharpmz_ram_a5.vhd')
rep('rtl_v/dpram.v rtl_v/dprom.v $(RTL)/sharpmz_top.sv', '../de25/rtl/ram_a5.sv ../de25/rtl/sharpmz_ram_a5.sv ../de25/rtl/wd1793_dpram_a5.sv $(RTL)/sharpmz_top.sv')
rep('$(RTL)/tape_ddr.sv', '../de25/rtl/tape_ddr_a5.sv')
rep(' $(RTL)/wd1793_mem.v', '')
rep('-cc $(V_OPT)', '-cc $(V_OPT) +define+MISTER_DE25=1')
open('Makefile', 'w').write(t)
# sim.v's looks into the RAMs: the array is one instance deeper here
t = open('sim.v').read()
t, n = re.subn(r'((?:lanes_n\d_ram|sysram))\.mem\[', r'\1.ram.mem[', t)
assert n == 5, n
open('sim.v', 'w').write(t)
EOP
if [ "${1:-}" = netlist ]; then
	make netlist; cp gen/sharpmz.v "$want/"; exit
fi
run "$@"
