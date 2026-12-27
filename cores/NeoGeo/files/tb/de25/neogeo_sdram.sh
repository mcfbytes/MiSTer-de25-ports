#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's SDRAM controller and mux on strict chip models (neogeo_sdram_tb.sv), then with one fault planted at a
# time, each of which must fail. usage: tb/de25/neogeo_sdram.sh [quick]   needs verilator on PATH
# env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_sdram; mkdir -p "$O"
one() { # NAME CONTROLLER MUX ARGS
	n=$1 c=$2 m=$3; shift 3
	verilator --binary --timing -j 1 -O3 -DMISTER_DE25 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-INITIALDLY \
		--top-module tb --Mdir "$O/obj_$n" tb/de25/neogeo_sdram_tb.sv tb/de25/neogeo_mem_models.sv de25/rtl/dpram_a5.sv \
		sys/de25/de25_sdram_clk.sv "$c" "$m" > "$O/$n.build" 2>&1 || { echo "FAIL $n: build"; grep '%Error' "$O/$n.build" | head -5; return 1; }
	"$O/obj_$n/Vtb" "$@" | grep -v '^- ' > "$O/$n.log"
	grep -q '^PASS ' "$O/$n.log"
}
C=de25/rtl/sdram_a5.sv M=rtl/mem/sdram_mux.sv f=0
one port $C $M +seed=1 || f=1; cat "$O/port.log" 2>/dev/null || :
[ "${1:-}" != quick ] || exit $f
k=0
while IFS='@' read -r name file expr; do
	[ -n "$name" ] || continue
	k=$((k + 1)); sed "$expr" "$file" > "$O/$name.sv"
	if cmp -s "$file" "$O/$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; f=1; continue; fi
	if [ "$file" = "$C" ]; then set -- "$O/$name.sv" $M; else set -- $C "$O/$name.sv"; fi
	if one "$name" "$1" "$2" +n=8000 > "$O/$name.out"; then echo "FAIL fault $name: not caught"; f=1
	elif [ -s "$O/$name.out" ]; then cat "$O/$name.out"; f=1
	else echo "ok   fault $name: caught ($(grep -m1 'FAIL\|[1-9][0-9]* rule breaks' "$O/$name.log" | cut -c1-110))"; fi
done <<'F'
no_early_precharge@de25/rtl/sdram_a5.sv@s/if (saved_one | saved_wr) begin/if (saved_wr) begin/;s/ap_v    <= 1;/ap_v    <= 0;/
no_bank_guard@de25/rtl/sdram_a5.sv@s/(ap_v & (a_bank == ap_bank)) | //
no_rfc_guard@de25/rtl/sdram_a5.sv@s/rf      <= 2'd2;/rf      <= 2'd0;/
one_word_sprites@rtl/mem/sdram_mux.sv@/CROM_RD_RUN    <= 1;/,/endif/s/SDRAM_ONE      <= 0;/SDRAM_ONE      <= 1;/
park_early@de25/rtl/sdram_a5.sv@s/if (hold) parked <= .*/if (hold) parked <= 1;/
trcd_one@de25/rtl/sdram_a5.sv@s/state      <= STATE_WAIT;/state      <= STATE_RW;/
F
if [ $f = 0 ]; then echo "PASSED: neogeo_sdram, $k planted faults caught"; else echo "FAILED: neogeo_sdram"; exit 1; fi
