#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The floppy controller as the DE25 build reads it (tb/de25/cpc_fdc_tb.sv): sectors of a DSK and an EDSK read and written,
# also across a 512-byte block, and disks mounted while the other drive turns. Planted faults must each fail.
# usage: tb/de25/cpc_fdc.sh   env: DE25_TB_OUT; verilator >= 5 on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "cpc_fdc.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/cpc_fdc.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
one() { # NAME U765
	verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -DMISTER_DE25 --top-module cpc_fdc_tb -Mdir "$out/$1" \
		tb/de25/cpc_fdc_tb.sv "$2" de25/rtl/ram_a5.sv > "$out/$1.log" 2>&1 && "$out/$1/Vcpc_fdc_tb" >> "$out/$1.log" 2>&1 || :
	grep -q '^PASS' "$out/$1.log"
}
fail=0; f=0; U=rtl/u765/u765.sv
one ok $U || fail=1
grep '^PASS\|^FAIL\|^BENCH\|^%Error' "$out/ok.log" | tail -12 || :
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" $U > "$out/f$f.sv"
	if cmp -s $U "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "f$f" "$out/f$f.sv"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f$f.log"; then echo "ok   fault $name: $(grep -m1 '^BENCH\|^FAIL' "$out/f$f.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f$f.log"; fail=1; fi
done <<'F'
size_set_once|s/^		logical_size = (16'h80 .*/		logical_size = 16'd0;/
track_information_port_dead|s/\.wren_a(sd_buff_wr & sd_ack & sd_buff_type == UPD765_SD_BUFF_TRACKINFO)/.wren_a(1'b0)/
mount_and_search_together|s/!scan_busy && !scan_take/1'b1/
cpu_writes_lost|s/\.wren_b(buff_wr)/.wren_b(1'b0)/
F
[ $fail = 0 ] && echo "PASSED: cpc_fdc, $f planted faults caught" || { echo "FAILED: cpc_fdc"; exit 1; }
