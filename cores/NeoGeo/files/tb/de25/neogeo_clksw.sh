#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The AES/MVS clock switch under traffic (neogeo_clksw_tb.sv) at several phases of the two PLLs, then with one fault
# planted at a time, each of which must fail. usage: tb/de25/neogeo_clksw.sh   needs verilator on PATH
# env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_clksw; mkdir -p "$O"
one() { # NAME PLL SDRAM DDRAM VID_START SEED
	verilator --binary --timing -j 1 -O3 -DMISTER_DE25 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-INITIALDLY -Wno-MULTIDRIVEN \
		--top-module tb -DVID_START="$5" --Mdir "$O/obj_$1" tb/de25/neogeo_clksw_tb.sv tb/de25/neogeo_mem_models.sv \
		sys/de25/de25_sdram_clk.sv "$2" "$3" "$4" > "$O/$1.build" 2>&1 || { echo "FAIL $1: build"; grep '%Error' "$O/$1.build" | head -5; return 1; }
	"$O/obj_$1/Vtb" +seed="$6" | grep -v '^- ' > "$O/$1.log"
	grep -q '^PASS ' "$O/$1.log"
}
P=de25/rtl/pll.sv S=de25/rtl/sdram_a5.sv D=de25/rtl/ddram_a5.sv f=0
for v in 0 1234 4400 7777; do one port$v $P $S $D $v $v || f=1; sed "s/^/phase $v: /" "$O/port$v.log"; done
k=0
while IFS='@' read -r name file expr; do
	[ -n "$name" ] || continue
	k=$((k + 1)); sed "$expr" "$file" > "$O/$name.sv"
	if cmp -s "$file" "$O/$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; f=1; continue; fi
	p=$P s=$S d=$D; case $file in $P) p="$O/$name.sv";; $S) s="$O/$name.sv";; $D) d="$O/$name.sv";; esac
	if one "$name" "$p" "$s" "$d" 1234 1 > "$O/$name.out"; then echo "FAIL fault $name: not caught"; f=1
	elif [ -s "$O/$name.out" ]; then cat "$O/$name.out"; f=1
	else echo "ok   fault $name: caught ($(grep -m1 'FAIL' "$O/$name.log" | cut -c1-110))"; fi
done <<'F'
no_sdram_park@de25/rtl/pll.sv@s/ & s_park\[1\] & s_idle\[1\]/ \& s_idle[1]/
no_ddr_drain@de25/rtl/pll.sv@s/ & s_park\[1\] & s_idle\[1\]/ \& s_park[1]/
no_quiesce@de25/rtl/pll.sv@s/tgt <= want; quiesce <= 1'b1;/tgt <= want;/
F
if [ $f = 0 ]; then echo "PASSED: neogeo_clksw, $k planted faults caught"; else echo "FAILED: neogeo_clksw"; exit 1; fi
