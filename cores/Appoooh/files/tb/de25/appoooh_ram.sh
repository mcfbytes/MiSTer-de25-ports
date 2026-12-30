#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/appoooh_memory_a5.sv against rtl/appoooh_memory.sv (appoooh_ram_tb.sv), and planted faults that must be seen.
# The line buffer's RAM is in appoooh_emu.sh.   usage: tb/de25/appoooh_ram.sh   (Verilator 5)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/appoooh_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
sed 's/^module appoooh_memory(/module memory_de10(/' rtl/appoooh_memory.sv > "$O/de10.sv"
go() {   # NAME FILE
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 1 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps --top-module appoooh_ram_tb \
		-CFLAGS -O2 --Mdir "$O/$1" -o sim -DMISTER_DE25=1 rtl/appoooh_pkg.sv rtl/segacrp2_315_5179.sv "$O/de10.sv" de25/rtl/sdp_a5.sv "$2" tb/de25/appoooh_ram_tb.sv \
		> "$O/$1.build" 2>&1 < /dev/null || { grep -A3 '%Error' "$O/$1.build" | head; echo "FAIL appoooh_ram: $1 does not build"; exit 1; }
	"$O/$1/sim" > "$O/$1.log" 2>&1 < /dev/null || true
}
fail=0; n=0
go good de25/rtl/appoooh_memory_a5.sv; grep '^PASS\|^FAIL' "$O/good.log" || true; grep -q '^PASS' "$O/good.log" || fail=1
while IFS='~' read -r name expr; do
	n=$((n + 1)); sed "$expr" de25/rtl/appoooh_memory_a5.sv > "$O/f.sv"
	if cmp -s "$O/f.sv" de25/rtl/appoooh_memory_a5.sv; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	go f "$O/f.sv"; if grep -q '^FAIL appoooh_ram' "$O/f.log"; then echo "ok   fault $name: $(grep '^FAIL appoooh_ram' "$O/f.log")"; else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
hole~s/at<32'h0e000/at<32'h10000/
sample_end~s/16'h8000:16'ha000/16'h8000:16'ha001/
high_pen~s/&&!robowres_mode;/;/
lookup_end~s/at<ROBOWRES_ROM_SIZE/at<ROBOWRES_ROM_SIZE+1/
clear~s/&clear_addr)clearing/\&clear_addr[12:1])clearing/
late_ram~s/(clearing||cpu_wr)/(clearing||cpu_wr\&\&!cpu_m1_q)/
EOF2
[ $fail = 0 ] && echo "PASSED: appoooh_ram, $n planted faults seen" || { echo "FAILED: appoooh_ram"; exit 1; }
