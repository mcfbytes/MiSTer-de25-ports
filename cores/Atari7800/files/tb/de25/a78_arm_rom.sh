#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# How long the 2600 ARM mappers' calls take here and on the DE10 (DDR reads of 172 ns, with and without a stall of 3 us in one
# of 64): the same bus traffic of eight kinds, and the DMA copies the mappers make. None may be longer, no word wrong, no SDRAM rule
# broken, refresh and the console's reads kept; then planted faults. Needs iverilog 12, or DE25_TB_IMAGE.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "a78_arm_rom.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/a78_arm_rom.sh
fi
MEM=rtl/arm_mapper_memory.sv STORE=de25/rtl/arm_rom_store.sv SD=de25/rtl/sdram_a5.sv
build() { # OUTPUT MEMORY STORE CONTROLLER
	rm -f "$1"
	iverilog -g2012 -DMISTER_DE25 -s tb -o "$1" tb/de25/a78_arm_rom_tb.sv tb/de25/a78_sdram_chip.sv rtl/ddram.sv "$2" "$3" "$4" \
		de25/rtl/cart_ram_tdp_a5.sv de25/rtl/cache_ram_a5.sv 2>&1 | grep -v 'sorry: constant selects' || :
}
rm -f "$O/arm10.vvp"
iverilog -g2012 -s tb -o "$O/arm10.vvp" tb/de25/a78_arm_rom_tb.sv rtl/arm_mapper_memory.sv rtl/ddram.sv rtl/cart_ram_tdp.sv rtl/cache_ram.v 2>&1 | grep -v 'sorry: constant selects' || :
build "$O/arm25.vvp" $MEM $STORE $SD
f=0
judge() { # NAME DE10-LOG DE25-LOG [quiet]
	grep '^CALL' "$2" > "$O/arm10.calls" || :; grep '^CALL' "$3" > "$O/arm25.calls" || :
	e=$(grep -h '^END' "$2" "$3" | grep -c '^END bad 0 ' || :)
	paste "$O/arm10.calls" "$O/arm25.calls" | awk -v name="$1" -v ends="$e" -v q="${4:-}" '
		{ if (NF!=6 || $2!=$5) odd++; k = $2==8 ? 1 : $2==10 ? 2 : 0; n[k]++; a[k]+=$3; b[k]+=$6; d=$6-$3; r=$6/$3; if (r>m[k]) m[k]=r; if (d>0) { l[k]++; if (k<2 && d>w) w=d } }
		END { ok = ends==2 && n[0]>0 && n[1]>0 && !odd && !l[0] && !l[1]
			if (q=="") printf "%s %-40s %3d calls, %.3f of the DE10 time, longest ratio %.3f; %d DMA copies, longest ratio %.3f; longer %d (by up to %.2f us)%s%s\n",
				ok?"ok  ":"FAIL", name, n[0], b[0]/a[0], m[0], n[1], m[1], l[0]+l[1], w*0.01397, n[2] ? sprintf("; %d copies no mapper makes, longest ratio %.3f, longer %d", n[2], m[2], l[2]) : "", ends==2?"":", BAD DATA OR NO END"; exit !ok }'
}
run() { # NAME ARGS...
	name=$1; shift
	vvp -n "$O/arm25.vvp" +LAT=457000 +STALL=3000000 +KIND=99 "$@" > "$O/arm25.log"
	for st in 0 3000000; do
		vvp -n "$O/arm10.vvp" +LAT=172000 +STALL=$st +KIND=99 "$@" > "$O/arm10.log"
		judge "$name, $([ $st = 0 ] && echo "DE10 without stalls" || echo "stalls on both")" "$O/arm10.log" "$O/arm25.log" || f=1
	done
	grep 'SDRAM:' "$O/arm25.log" | tail -1
}
for kb in 32 64 128; do run "$kb KB" +KB=$kb +CALLS=16; done
for kb in 256 512; do for seed in 5 9; do
	run "$kb KB at random, seed $seed" +KB=$kb +CALLS=32 +seed=$seed
	run "$kb KB, 48 KB in use, seed $seed" +KB=$kb +CALLS=48 +WS=48 +SCENE=8 +seed=$seed
done; done
# not judged by itself: two words of a line and nothing else on the bus, which no program can do
vvp -n "$O/arm10.vvp" +LAT=172000 +KIND=9 +CALLS=4 +KB=512 > "$O/arm10.log"; vvp -n "$O/arm25.vvp" +LAT=457000 +KIND=9 +CALLS=4 +KB=512 > "$O/arm25.log"
judge "nothing but misses, in pairs" "$O/arm10.log" "$O/arm25.log" | sed 's/^[a-zFAIL]* */info /' || :

A="+KB=512 +WS=48 +SCENE=8 +CALLS=16 +KIND=99"
vvp -n "$O/arm10.vvp" +LAT=172000 $A > "$O/arm10.log"
plant() { # NAME FILE SED
	sed "$3" "$2" > "$O/arm_bad.sv"
	if cmp -s "$O/arm_bad.sv" "$2"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	m=$MEM t=$STORE s=$SD; case $2 in "$MEM") m="$O/arm_bad.sv";; "$STORE") t="$O/arm_bad.sv";; *) s="$O/arm_bad.sv";; esac
	build "$O/arm25_bad.vvp" "$m" "$t" "$s"
	[ -f "$O/arm25_bad.vvp" ] || { echo "FAIL fault '$1' does not build"; f=1; return; }
	vvp -n "$O/arm25_bad.vvp" +LAT=457000 +STALL=3000000 $A > "$O/arm25_bad.log"
	if judge "$1" "$O/arm10.log" "$O/arm25_bad.log" q; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "an answer before its word is here" $MEM 's/store_got\[req_addr\[4:2\]\]/1'"'"'b1/'
plant "a fetch before its word is here" $MEM 's/line_match && fetch_have\[mem_addr\[4:2\]\]/line_match/'
plant "a line of the store valid from its first word" $STORE "s/{w == 3'd7, cur\[19:17\]}/{1'b1, cur[19:17]}/"
plant "a line given up at its first word still in the store" $STORE 's/ \&\& !(tag_we \&\& req_addr\[16:5\] == cur\[16:5\])//'
plant "the words' order not the controller's" $STORE "s/\.ord(cur_ord)/.ord(6'o21)/"
plant "the next line not sent for early" $STORE 's/wire        ask_early = /wire        ask_early = 1'"'"'b0 \&\& /'
plant "the first word last" $STORE 's/ln_addr <= req_addr;/ln_addr <= req_addr ^ 1;/'
plant "a refresh while a line is open" $SD 's/ref_ok = ln_free \&\& (!ln_pend || ln_wait)/ref_ok = 1'"'"'b1/'
[ $f = 0 ] && echo "PASSED: a78_arm_rom" || { echo "FAILED: a78_arm_rom"; exit 1; }
