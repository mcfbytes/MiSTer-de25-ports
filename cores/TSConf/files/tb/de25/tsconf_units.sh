#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Lockstep of the forms MISTER_DE25 gives with upstream's text at BASE (tb/de25/tsconf_units_tb.sv): the 28 MHz enable, the
# renderer's and the interrupt counter's synchronous reset, the FIFOs, the one-writer RAM. Planted faults must each fail.
# usage: tb/de25/tsconf_units.sh [BASE]   (Icarus >= 12)   env: DE25_TB_OUT; DE25_TB_IMAGE if the host has no Icarus;
# DE25_TB_BASEDIR, a directory with BASE's text, where there is no git history
set -eu
cd "$(dirname "$0")/../.."
BASE=${1:-a625a30}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/tsconf_units.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"
sed -n '/^reg t28 = 0/,/^end/p' TSConf.sv > "$out/ok/tsconf_ce.vh"
[ "$(wc -l < "$out/ok/tsconf_ce.vh")" = 7 ] || { echo "FAILED: tsconf_units, no enable in TSConf.sv"; exit 1; }
up() { if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/$1"; else git show "$BASE:$1"; fi; }
FILES="rtl/video/video_ts_render.v rtl/z80/zint.v rtl/periph/keyboard.v"
: > "$out/up.v"
for f in $FILES; do cp "$f" "$out/ok"; m=$(basename "$f" .v); up "$f" | sed "s/^module $m\\b/module ${m}_up/" >> "$out/up.v"; echo >> "$out/up.v"; done
cp de25/rtl/snes_fifo_a5.sv de25/rtl/tsconf_dpram_a5.sv "$out/ok"
one() { # DIRECTORY LATENCY SKEW
	run "iverilog -g2012 -DMISTER_DE25 -DFIFO_LAT=$2 -I$1 -Irtl -s tsconf_units_tb -P tsconf_units_tb.SKEW=$3 -o $1/v tb/de25/tsconf_units_tb.sv $1/*.v $1/*.sv $out/up.v && vvp -n $1/v" > "$1/log" 2>&1
	grep -q '^PASS' "$1/log"
}
fail=0
for a in "1 0" "2 300"; do
	# shellcheck disable=SC2086
	one "$out/ok" $a || fail=1
	grep -v finish "$out/ok/log" | tail -6
done
f=0
while IFS='|' read -r name says file expr; do
	f=$((f + 1)); d="$out/f$f"; mkdir "$d"; cp "$out"/ok/*.v "$out"/ok/*.sv "$out"/ok/*.vh "$d"
	sed "$expr" "$out/ok/$file" > "$d/$file"
	if cmp -s "$out/ok/$file" "$d/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$d" 1 0; then echo "FAIL fault $name: not caught"; fail=1
	elif grep '^FAIL ' "$d/log" | grep -vq "^FAIL $says"; then echo "FAIL fault $name: another message than '$says'"; grep '^FAIL ' "$d/log" | head -3; fail=1
	elif grep -q "^FAIL $says" "$d/log" && grep -q '^FAIL:' "$d/log"; then echo "ok   fault $name: $(grep -m1 '^FAIL' "$d/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
done <<'R'
enable_a_clock_early|ce_28m is not|tsconf_ce.vh|s/ce_28m   <= ce_28m_p/ce_28m   <= t28 ^ t28_d/
renderer_mask_missing|video_ts_render differs|video_ts_render.v|s/wire \[4:0\] cyc = reset ? 5'b10000 : cyc_r;/wire [4:0] cyc = cyc_r;/
renderer_clear_missing|video_ts_render differs|video_ts_render.v|s/pix_cnt_r <= 3'b100;/pix_cnt_r <= pix_cnt_r;/
interrupt_counter_not_cleared|zint differs|zint.v|s/intctr <= 1'b0;/intctr <= intctr;/
keyboard_word_wrong|scancode|keyboard.v|s/if (fifo_rdreq \&\& !fifo_empty) fifo_q_r/if (!fifo_empty) fifo_q_r/
ram_new_data|the RAM's word|tsconf_dpram_a5.sv|s/qb <= mem\[address_b\];/qb <= wren_a \&\& address_a == address_b ? data_a : mem[address_b];/
R
[ $fail = 0 ] && echo "PASSED: tsconf_units, 2 runs, $f planted faults caught" || { echo "FAILED: tsconf_units"; exit 1; }
