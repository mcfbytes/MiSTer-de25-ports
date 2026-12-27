#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own benches on Icarus: `ram` the RAM and FIFO forms (c128_ram_tb.sv), `video` the picture's clock selector
# (c128_video_tb.sv), `ddr` the arbiter's hold (c128_ddr_tb.sv), `sbs` the side-by-side panel on a slow DDR (c128_sbs_tb.sv); after each, every planted fault must fail.
# usage: tb/de25/c128_ram.sh [ram|video|ddr|sbs ...]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/c128_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
files() {
	case $1 in
	ram)   echo "tb/de25/c128_ram_tb.sv tb/de25/c128_syncram.sv de25/rtl/ram_a5.sv sys/lw_cdc.sv de25/rtl/vdcram_a5.sv de25/rtl/iecdrv_misc_a5.sv de25/rtl/fdc1772_dpram_a5.sv de25/rtl/c128_fifo_a5.sv de25/rtl/c64_opl_a5.sv rtl/iec_drive/iecdrv_rom.sv";;
	video) echo "tb/de25/c128_video_tb.sv tb/de25/c64_clk_models.sv de25/rtl/pll_c128.sv rtl/video_switch.sv rtl/video_sync.sv";;
	ddr)   echo "tb/de25/c128_ddr_tb.sv tb/de25/c64_clk_models.sv rtl/iec_drive/iec_ddram.sv";;
	sbs)   echo "tb/de25/c128_sbs_tb.sv tb/de25/c128_syncram.sv rtl/video_side_by_side.sv rtl/video_sync.sv de25/rtl/c128_fifo_a5.sv de25/rtl/ram_a5.sv sys/lw_cdc.sv";;
	esac
}
one() { # BENCH "FILES" PARAMETERS
	a=; for y in $3; do a="$a -P c128_$1_tb.$y"; done
	run "iverilog -g2012 -DMISTER_DE25 -DMISTER_LW -DMISTER_OCRAM -s c128_$1_tb -o $out/v $a $2 && vvp -n $out/v" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
fail=0; n=0; f=0
for b in ${*:-ram video ddr sbs}; do
	F=$(files "$b"); [ -n "$F" ] || { echo "c128_ram.sh: no bench $b" >&2; exit 2; }
	case $b in
	ram)   set -- "SEED=1" "SEED=11 TV=15278" "SEED=21 TV=15860 T48=20370";;
	video) set -- "SEED=1" "SEED=2 PHV=3 PHD=101 DV=300000" "SEED=3 PHV=500 PHD=7 DV=9000";;
	ddr)   set -- "SEED=1" "SEED=2 DV=5000" "SEED=3 DV=11000";;
	sbs)   set -- "SEED=1" "SEED=2 VW=1000 VH=120" "SEED=3 VW=333 VH=41";;
	esac
	for x in "$@"; do n=$((n + 1)); one "$b" "$F" "$x" || fail=1; echo "$b $x:"; grep -v 'finish\|warning' "$out/log" | tail -8; done
	one "$b" "$F" "SEED=5" || { echo "FAIL base: the unfaulted design does not pass at the faults' setting"; fail=1; }
	while IFS='|' read -r w name file expr; do
		[ "$w" = "$b" ] || continue
		f=$((f + 1)); sed "$expr" "$file" > "$out/f.sv"
		if cmp -s "$file" "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		if one "$b" "$(echo " $F " | sed "s# $file # $out/f.sv #")" "SEED=5"; then echo "FAIL fault $name: not caught"; fail=1
		elif grep -q '^BENCH' "$out/log" || { [ "$name" = never_moves ] && grep -q '^FAIL timeout' "$out/log"; }; then echo "ok   fault $name: $(grep -m1 '^BENCH\|^FAIL' "$out/log")"
		else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
	done <<'EOF'
ram|vdc_no_hold|de25/rtl/vdcram_a5.sv|s/rd_d ? q : held/q/
ram|rom_no_hold|rtl/iec_drive/iecdrv_rom.sv|s/ram_rd ? ram_q : ram_h/ram_q/
ram|track_one_clock|de25/rtl/iecdrv_misc_a5.sv|s/q_a <= ra;/q_a <= data_a;/
ram|pixel_late_empty|de25/rtl/c128_fifo_a5.sv|s/rbin_n == g2b(wg_r)/rbin == g2b(wg_r)/
ram|pixel_no_full|de25/rtl/c128_fifo_a5.sv|s/wrreq & ~full/wrreq/
ram|opl_late_empty|de25/rtl/c64_opl_a5.sv|s/rbin_n == g2b(wg_r)/rbin == g2b(wg_r)/
video|never_moves|de25/rtl/pll_c128.sv|s/sel <= ~s_vic\[2\];/sel <= sel;/
video|no_unlock|de25/rtl/pll_c128.sv|s/{&cnt, sel}/{1'b1, sel}/
video|wrong_source|rtl/video_switch.sv|s/vidout <= vids\[selected\];/vidout <= vids[1];/
ddr|no_wait|rtl/iec_drive/iec_ddram.sv|s/if (quiesce) state <= CHOOSE;/if (1'b0) state <= CHOOSE;/
ddr|early_idle|rtl/iec_drive/iec_ddram.sv|s/^\tcase (state)$/\tif (quiesce) idle <= 1; case (state)/
sbs|one_bank|rtl/video_side_by_side.sv|s/vdc_line\[{line_y\[0\], source_x/vdc_line[{1'b0, source_x/
sbs|same_line|rtl/video_side_by_side.sv|s/line_blank ? 10'd0 : line_y + 1'd1/line_y/
sbs|no_tag|rtl/video_side_by_side.sv|s/\&\& bank_line\[line_y\[0\]\] == line_y//
EOF
done
[ $fail = 0 ] && echo "PASSED: c128_ram, $n runs, $f planted faults caught" || { echo "FAILED: c128_ram"; exit 1; }
