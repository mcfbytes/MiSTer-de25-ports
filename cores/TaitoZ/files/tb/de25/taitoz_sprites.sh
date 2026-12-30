#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sprite_draw.sv (taito_sprite_tb.sv): the DE25 text draws what the DE10 text draws, random sprites at several DDR latencies; the fullest
# lists fit their time at this board's latency; a planted fault each way.
# usage: tb/de25/taitoz_sprites.sh   needs Verilator; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/taito_sprites
mkdir -p "$O"
build() {   # NAME FILE DEFINES...
	b=$1 f=$2; shift 2
	verilator --binary --timing -j 2 -Wno-fatal -Wno-BLKANDNBLK --no-assert --x-assign 0 --x-initial 0 "$@" --Mdir "$O/$b" --top-module taito_sprite_tb \
		de25/rtl/ram_a5.sv rtl/system_consts.sv rtl/ddram.sv rtl/savestates.sv rtl/memory_stream.sv rtl/ram.sv "$f" tb/de25/taito_sprite_tb.sv \
		> "$O/$b.log" 2>&1 || { grep -m10 '%Error' "$O/$b.log"; echo "FAIL taito_sprite: $b does not build"; exit 1; }
}
# the DE10 text of the one file, the rest of the build alike
python3 -I - rtl/sprite_draw.sv "$O/de10.sv" "$O/bad.sv" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
d = re.sub(r'`ifdef MISTER_DE25\n(.*?)`endif\n', lambda m: m.group(1).split('`else\n')[1] if '`else\n' in m.group(1) else '', t, flags=re.S)
assert 'MISTER_DE25' not in d and d != t
open(sys.argv[2], 'w').write(d)
b = t.replace("gfx_ask[1:0] ^ {2{flip_x}}", "gfx_ask[1:0]")
assert b != t
open(sys.argv[3], 'w').write(b)
PYEOF
build de25 rtl/sprite_draw.sv -DMISTER_DE25
build de10 "$O/de10.sv" -DMISTER_DE25
build bad "$O/bad.sv" -DMISTER_DE25
fail=0
go() { b=$1; shift; timeout 900 "$O/$b/Vtaito_sprite_tb" "$@" > "$O/run.log" 2>&1 || true; grep '^FAIL' "$O/run.log" || true; grep -q '^PASS' "$O/run.log" || fail=1; sed -n 's/^HASH //p' "$O/run.log"; }
ref=$(go de10 +MODE=1 +N=400 +RL=9)
[ -n "$ref" ] || { echo "FAIL the DE10 text drew nothing"; fail=1; }
for c in "9 0 0" "22 0 0" "33 7 2" "60 3 0"; do
	set -- $c
	h=$(go de25 +MODE=1 +N=400 +RL="$1" +GAP="$2" +WG="$3")
	if [ "$h" = "$ref" ]; then echo "ok   400 random sprites, read $1 gap $2 write $3: the DE10 text's frame buffer ($h)"; else echo "FAIL read $1: frame buffer $h, not $ref"; fail=1; fi
done
h=$(go bad +MODE=1 +N=400 +RL=22)
if [ "$h" != "$ref" ]; then echo "ok   fault: the chunks of a flipped sprite asked for in the wrong order: seen"; else echo "FAIL the fault was not seen"; fail=1; fi
# the most a list can hold (43 readings a line of the sprite chip), for two frames (30 Hz games) and for one (Battle Shark):
# TEXT READ GAP; 22 is ddr_ll's latency here, 33 half as much again
over=0
for c in "de10 9 0" "de10 22 0" "de25 22 4" "de25 33 4"; do
	for l in "348 64 1742000" "512 43 1742000" "172 64 872000" "512 21 872000"; do
		set -- $c $l
		go "$1" +RL="$2" +GAP="$3" +N="$4" +LN="$5" > /dev/null
		t=$(sed -n 's/.*lines, \([0-9]*\) clocks.*/\1/p' "$O/run.log")
		if [ "$t" -le "$6" ]; then v=fits; else v=LATE; fi
		echo "$1 text, read $2 gap $3: $4 sprites of $5 lines: $t of $6 clocks, $v"
		case "$1 $v" in "de25 LATE") fail=1 ;; "de10 LATE") over=1 ;; esac
	done
done
[ $over = 1 ] || { echo "FAIL the DE10 text at this board's latency was expected late once"; fail=1; }
[ $fail = 0 ] && echo "taitoz_sprites: PASS" || { echo "taitoz_sprites: FAIL"; exit 1; }
