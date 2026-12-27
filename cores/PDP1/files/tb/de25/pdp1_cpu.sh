#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# src/cpu.v on random programs (pdp1_cpu_tb.sv), as the DE10 reads it (with src/memory.v's divider and RAM on models) and as the
# DE25 does. The registers after every instruction, and every count of the shift, multiply and divide steps, must agree.
# Two planted faults (one shift too few; a main memory one clock slower) must be found. Not compared: szs of switch 6, undefined upstream (de25/NOTES.md).
# usage: tb/de25/pdp1_cpu.sh   (needs Verilator 5; about 30 million clocks for each of four builds)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
. "$(dirname "$0")/pdp1_lib.sh"
TB="tb/de25/pdp1_models.sv tb/de25/pdp1_cpu_tb.sv"
# shellcheck disable=SC2086
build de10 pdp1_cpu_tb -DPDP1_M10K src/definitions.v $TB "$O/memory.v" src/cpu.v
# shellcheck disable=SC2086
build de25 pdp1_cpu_tb -DMISTER_DE25 $TB de25/rtl/ram_a5.sv de25/rtl/pdp1_mem_a5.sv src/cpu.v
sed "s/if (i < num_shift)/if (i + 1 < num_shift)/" src/cpu.v > "$O/fault.v"
! cmp -s src/cpu.v "$O/fault.v" || bad "the fault changes nothing"
# shellcheck disable=SC2086
build fault pdp1_cpu_tb -DMISTER_DE25 $TB de25/rtl/ram_a5.sv de25/rtl/pdp1_mem_a5.sv "$O/fault.v"
python3 -I - "$O" <<'PYEOF'
import re, sys
t = open('de25/rtl/pdp1_mem_a5.sv').read()
t, n = re.subn(r"q_a   <= fwd \? fwd_d : ram_q;", "late <= fwd ? fwd_d : ram_q; q_a <= late;", t)
t, m = re.subn(r"reg         fwd   = 1'b0;", "reg [17:0] late = 0; reg fwd = 1'b0;", t)
assert n == m == 1, 'the slow memory changes nothing'
open(sys.argv[1] + '/slow.sv', 'w').write(t)
PYEOF
# shellcheck disable=SC2086
build slow pdp1_cpu_tb -DMISTER_DE25 $TB de25/rtl/ram_a5.sv "$O/slow.sv" src/cpu.v
for a in de10 de25 fault slow; do
	"$O/$a.obj/tb" > "$O/$a.out" 2>&1 || bad "$a stopped: $(tail -1 "$O/$a.out")"
	grep -E '^([0-9]+ [0-7]+: |END |ran )' "$O/$a.out" > "$O/$a.log" || bad "$a printed nothing"      # not Verilator's own lines: they hold times
done
echo "$(grep -c : "$O/de25.log") instructions; $(tail -2 "$O/de25.log")"
grep -q '^END 0 gaps' "$O/de25.log" || bad "an instruction or a shift count never ran"
cmp "$O/de10.log" "$O/de25.log" && echo "the two texts agree" || bad "the two texts differ"
for f in fault slow; do
	if cmp -s "$O/de10.log" "$O/$f.log"; then bad "the planted fault '$f' was not found"
	else echo "$f: found, first at $(diff "$O/de10.log" "$O/$f.log" | sed -n 2p)"; fi
done
finish
