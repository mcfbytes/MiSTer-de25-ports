#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DDR client (neogeo_ddram_tb.sv) at 172, 457 and 3,400 ns (17, 44 and 326 clocks), then with planted faults.
# usage: tb/de25/neogeo_ddram.sh   needs verilator on PATH   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_ddram; mkdir -p "$O"
mk() { verilator --binary --timing -j 1 -O3 -DMISTER_DE25 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
	--top-module tb --Mdir "$O/obj_$1" tb/de25/neogeo_ddram_tb.sv tb/de25/neogeo_mem_models.sv "$2" > "$O/$1.build" 2>&1 ||
	{ echo "FAILED: neogeo_ddram, build"; grep '%Error' "$O/$1.build" | head; exit 1; }; }
f=0; D=de25/rtl/ddram_a5.sv
mk port $D
for l in 17 44 326; do "$O/obj_port/Vtb" +lat=$l | grep -v '^- ' > "$O/$l.log" || :; cat "$O/$l.log"; grep -q '^PASS' "$O/$l.log" || f=1; done
k=0
while IFS='@' read -r name expr; do
	[ -n "$name" ] || continue
	k=$((k + 1)); sed "$expr" $D > "$O/$name.sv"
	if cmp -s $D "$O/$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; f=1; continue; fi
	mk "$name" "$O/$name.sv"; "$O/obj_$name/Vtb" +lat=44 | grep -v '^- ' > "$O/$name.log" || :
	if grep -q '^PASS' "$O/$name.log"; then echo "FAIL fault $name: not caught"; f=1; else echo "ok   fault $name: caught ($(grep -m1 FAIL "$O/$name.log"))"; fi
done <<'F'
no_read_ahead@s/S_NEXT: if (valid\[idx_n\] \&\& tag\[idx_n\] == a_next\[27:4\])/S_NEXT: if (1'b1)/
lines_kept_over_a_write@s/valid  <= 0;/valid  <= valid;/
idle_too_early@s/ \& (state == S_IDLE) \& ~ram_read/ \& ~ram_read/
F
if [ $f = 0 ]; then echo "PASSED: neogeo_ddram, $k planted faults caught"; else echo "FAILED: neogeo_ddram"; exit 1; fi
