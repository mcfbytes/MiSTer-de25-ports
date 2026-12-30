#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/drmicro_memory_a5.sv against rtl/drmicro_memory.sv (drmicro_ram_tb.sv), and planted faults that must be seen.
# The line buffer's RAM is in drmicro_emu.sh.   usage: tb/de25/drmicro_ram.sh   (Verilator 5)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/drmicro_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
sed 's/^module drmicro_memory(/module memory_de10(/' rtl/drmicro_memory.sv > "$O/de10.sv"
go() {   # NAME FILE
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 1 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps --top-module drmicro_ram_tb \
		-CFLAGS -O2 --Mdir "$O/$1" -o sim -DMISTER_DE25=1 rtl/drmicro_pkg.sv "$O/de10.sv" de25/rtl/sdp_a5.sv "$2" tb/de25/drmicro_ram_tb.sv \
		> "$O/$1.build" 2>&1 < /dev/null || { grep -A3 '%Error' "$O/$1.build" | head; echo "FAIL drmicro_ram: $1 does not build"; exit 1; }
	"$O/$1/sim" > "$O/$1.log" 2>&1 < /dev/null || true
}
fail=0; n=0
go good de25/rtl/drmicro_memory_a5.sv; grep '^PASS\|^FAIL' "$O/good.log" || true; grep -q '^PASS' "$O/good.log" || fail=1
while IFS='~' read -r name expr; do
	n=$((n + 1)); sed "$expr" de25/rtl/drmicro_memory_a5.sv > "$O/f.sv"
	if cmp -s "$O/f.sv" de25/rtl/drmicro_memory_a5.sv; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	go f "$O/f.sv"; if grep -q '^FAIL drmicro_ram' "$O/f.log"; then echo "ok   fault $name: $(grep '^FAIL drmicro_ram' "$O/f.log")"; else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
rom_end~s/at<ROM_GFX1_BASE)prog/at<=ROM_GFX1_BASE)prog/
plane~s/(p+1)\*8192)gfx/(p+1)*8192-1)gfx/
lookup_end~s/at<ROM_SIZE/at<ROM_SIZE+1/
clear~s/&clear_addr)clearing/\&clear_addr[13:1])clearing/
late_ram~s/(clearing||cpu_wr)/(clearing||cpu_wr\&\&!from_rom)/
video~s/{2'b10,video_addr}/{2'b10,video_addr^12'd1}/
EOF2
[ $fail = 0 ] && echo "PASSED: drmicro_ram, $n planted faults seen" || { echo "FAILED: drmicro_ram"; exit 1; }
