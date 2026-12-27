#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's replacements in the Archimedes core against what they stand for (tb/de25/archie_units_tb.sv): the page
# table lookup in lockstep with upstream's, the RAMs of de25/rtl/archie_ram_a5.sv against models of upstream's, and
# de25/rtl/video_clk.sv's profile changes. Planted faults must each fail.
# usage: tb/de25/archie_units.sh   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/archie_units.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 4g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"; python3 -I tb/de25/archie_text.py "$out/ok"
cp rtl/memc_translator.v de25/rtl/archie_ram_a5.sv de25/rtl/ram_a5.sv de25/rtl/video_clk.sv "$out/ok"
sed "s#\"cmos.hex\"#\"$out/ok/cmos.hex\"#" tb/de25/archie_units_tb.sv > "$out/tb.sv"
one() { # BENCH DIRECTORY
	run "iverilog -g2012 -DMISTER_DE25 -s archie_$1_tb -o $2/v $out/tb.sv $2/memc_translator.v $2/translator_up.v $2/archie_ram_a5.sv $2/ram_a5.sv $2/video_clk.sv && vvp -n $2/v" > "$2/log" 2>&1
	grep -q '^PASS' "$2/log"
}
fail=0
for b in translator ram vclk; do
	one $b "$out/ok" || fail=1
	grep '^PASS\|^FAIL\|BENCH\|rror' "$out/ok/log" | tail -8
done
f=0
while IFS='|' read -r name b file expr; do
	f=$((f + 1)); d="$out/f$f"; mkdir "$d"; cp "$out/ok/"* "$d"
	sed "$expr" "$out/ok/$file" > "$d/$file"
	if cmp -s "$out/ok/$file" "$d/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$b" "$d"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$d/log"; then echo "ok   fault $name: $(grep -m1 'BENCH\|^FAIL' "$d/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
done <<'R'
highest_entry_wins|translator|memc_translator.v|s/hit\[2\*c\] ? num\[2\*c\] : num\[2\*c+1\]/hit[2*c+1] ? num[2*c+1] : num[2*c]/
half_the_entries|translator|memc_translator.v|s/hit\[2\*c\] | hit\[2\*c+1\]/hit[2*c]/
cmos_bytes_swapped|ram|archie_ram_a5.sv|s/lane ? odd : even/lane ? even : odd/
cmos_lane_early|ram|archie_ram_a5.sv|s/assign q_a = lane ?/assign q_a = address_a[0] ?/
cache_one_clock_early|ram|archie_ram_a5.sv|s/o_read_data <= q;/o_read_data <= mem_now;/;s/^reg \[DATA_WIDTH-1:0\] q;/reg [DATA_WIDTH-1:0] q; wire [DATA_WIDTH-1:0] mem_now = line[i_address];/
clocks_swapped|vclk|video_clk.sv|s/.inclk1x(c50), .inclk2x(c72)/.inclk1x(c72), .inclk2x(c50)/
no_settling|vclk|video_clk.sv|s/if (&cnt) bsy/if (cnt == 3) bsy/
R
[ $fail = 0 ] && echo "PASSED: archie_units, 3 benches, $f planted faults caught" || { echo "FAILED: archie_units"; exit 1; }
