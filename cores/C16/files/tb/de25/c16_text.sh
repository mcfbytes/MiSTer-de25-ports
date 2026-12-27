#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The TED's and the SIDs' text with MISTER_DE25 against upstream's (tb/de25/c16_text_tb.sv): every output, clock by clock,
# as a hash. And upstream's fault in the TED: with "wide" its picture is one long blank, here it is 320 pixels a line.
# usage: tb/de25/c16_text.sh   (needs Verilator 5)   env: DE25_TB_OUT (default tb/out/de25)   Status: de25/NOTES.md
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "c16_text.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/c16_text; mkdir -p "$O"
S="rtl/sid/sid_dac.sv rtl/sid/sid_envelope.sv rtl/sid/sid_filter.sv rtl/sid/sid_tables.sv rtl/sid/sid_voice.sv rtl/sid/sid_top.sv"
# The reference is a set of scratch copies. Verilator refuses upstream's nets assigned in an always block and its bus_data written with
# both = and <=, which would also race with the bench. Only those four declarations and four assignments change.
# It refuses upstream's `wire` for a function's argument too: `input`, which is the direction it has without a word.
for m in filter tables; do sed -e '/^function/s/(wire /(input /' -e '/^function/s/, wire signed/, input signed/' rtl/sid/sid_$m.sv > "$O/sid_${m}_up.sv"; done
[ "$(diff rtl/sid/sid_filter.sv "$O/sid_filter_up.sv" | grep -c '^>') $(diff rtl/sid/sid_tables.sv "$O/sid_tables_up.sv" | grep -c '^>')" = "3 3" ] ||
	{ echo "FAILED: c16_text, the functions' edits do not match"; exit 1; }
U=$O/sid_top_up.sv
sed -e 's/^wire\( *\[7:0\] *\(_st_out\|p_t_out\|ps__out\|pst_out\)\[N\*3\];\)/reg \1/' -e 's/bus_data\[i\] = /bus_data[i] <= /' rtl/sid/sid_top.sv > "$U"
[ "$(diff rtl/sid/sid_top.sv "$U" | grep -c '^>')" = 8 ] || { echo "FAILED: c16_text, the reference's edits do not match"; exit 1; }
run() { # NAME DEFINES FILES
	d=$O/$1; defs=$2; shift 2
	# shellcheck disable=SC2086
	verilator --binary --timing -j 1 -Wno-fatal -Wno-lint -Wno-style $defs --top-module tb --Mdir "$d" -o t tb/de25/c16_text_tb.sv "$@" > "$d.build" 2>&1 ||
		{ tail -5 "$d.build"; echo "FAILED: c16_text, $d does not build"; exit 1; }
	"$d/t" | grep -E '^([0-9]+ hash|wide)' > "$d.log"      # the bench's lines: Verilator's own carry times
}
f=0
# shellcheck disable=SC2086
{ run sid_up "" rtl/sid/sid_dac.sv rtl/sid/sid_envelope.sv "$O/sid_filter_up.sv" "$O/sid_tables_up.sv" rtl/sid/sid_voice.sv "$U"; run sid_a5 -DMISTER_DE25 $S; }
if cmp "$O/sid_up.log" "$O/sid_a5.log" && [ "$(sort -u "$O/sid_a5.log" | wc -l)" = 40 ]; then echo "ok   SID: $(wc -l < "$O/sid_a5.log") hashes equal"; else echo "FAIL SID"; f=1; fi
run ted_up -DTB_TED rtl/ted.v; run ted_a5 "-DTB_TED -DMISTER_DE25" rtl/ted.v
grep '^wide 0' "$O/ted_up.log" > "$O/ted_up0"; grep '^wide 0' "$O/ted_a5.log" > "$O/ted_a50"
if cmp "$O/ted_up0" "$O/ted_a50" && [ "$(wc -l < "$O/ted_a50")" = 5 ]; then echo "ok   TED: $(tail -1 "$O/ted_a50") clocks of a line, equal"; else echo "FAIL TED"; f=1; fi
u=$(sed -n 's/^wide 1 visible //p' "$O/ted_up.log"); a=$(sed -n 's/^wide 1 visible //p' "$O/ted_a5.log")
echo "     wide: $u clocks of a line visible in upstream's text, $a here"
if [ "$a" = 1280 ] && [ "$u" -lt 100 ]; then echo "ok   TED: wide"; else echo "FAIL TED: wide, 1280 expected here and none in upstream's"; f=1; fi
# planted faults: one in each SID file that the port changed, and the TED's constant
fault() { # NAME sid|ted FILE EDIT
	mkdir -p "$O/f/$1"; sed "$4" "$3" > "$O/f/$1/$(basename "$3")"
	if cmp -s "$3" "$O/f/$1/$(basename "$3")"; then echo "FAIL fault $1: the edit matched nothing"; f=1; return; fi
	# shellcheck disable=SC2046
	if [ "$2" = sid ]; then run "f_$1" -DMISTER_DE25 $(echo "$S" | tr ' ' '\n' | sed "s#^$3\$#$O/f/$1/$(basename "$3")#"); else run "f_$1" "-DTB_TED -DMISTER_DE25" "$O/f/$1/$(basename "$3")"; fi
	if [ "$(wc -l < "$O/f_$1.log")" != "$(wc -l < "$O/$2_a5.log")" ]; then echo "FAIL fault $1: did not run to its end"; f=1
	elif cmp -s "$O/f_$1.log" "$O/$2_a5.log"; then echo "FAIL fault $1: not caught"; f=1
	else echo "ok   fault $1: caught"; fi
}
fault voice_clamp sid rtl/sid/sid_filter.sv 's/clamp18 = ^x\[18:17\] ? {x\[18\], {17{x\[17\]}}} : x\[17:0\];/clamp18 = x[17:0] ^ {17'"'"'d0, x[18]};/'
fault curve_sign sid rtl/sid/sid_tables.sv 's/tanh_y_mirror = x_neg ? -y : y;/tanh_y_mirror = y;/'
fault bus_value sid rtl/sid/sid_top.sv 's/^\(.*\)bus_data\[i\] <= data_in;/\1bus_data[i] <= {data_in[7:1], 1'"'"'b0};/'
fault char_base ted rtl/ted.v 's/charbase<=data_in\[7:2\];/charbase<=data_in[7:2]^6'"'"'d1;/'
[ $f = 0 ] && echo "PASSED: c16_text" || { echo "FAILED: c16_text"; exit 1; }
