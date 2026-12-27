#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The machine with the real T80 (laser_t80_tb.sv) in the DE25 build's text and RAM modules, run by Verilator.
# ROM=own puts a small ROM of our own in place of the BASIC ROM: it clears the screen, writes READY and stops. PARTS: which
# parts of the bench, side by side. F: two planted faults, no vz_hold and a vz_hold of one clock; the bench must see both.
# usage: [ROM=own] [PARTS="boot vz1 vz3 hold1 hold3"] tb/de25/laser_t80.sh [F]   (needs GHDL 4 and Verilator 5)
#   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/laser_t80
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/laser_vhdl.sh "$O"
if [ "${ROM:-}" = own ]; then
	python3 -I - "$O/own.hex" <<'PYEOF'
import sys
# DI; LD HL,7000h; LD DE,7001h; LD BC,511; LD (HL),20h; LDIR; a second LDIR as a pause; LD HL,text; LD DE,7000h; LD BC,5; LDIR; JR $
c = bytes.fromhex('F3 210070 110170 01FF01 3620 EDB0 210070 110070 010002 EDB0 212600 110070 010500 EDB0 18FE')
r = (c.ljust(0x26, b'\0') + b'READY').ljust(16384, b'\xff')
assert len(c) <= 0x26
open(sys.argv[1], 'w').write('\n'.join('%02x' % x for x in r) + '\n')
PYEOF
	sed -i "s#rtl/roms/sysrom\.hex#$O/own.hex#" "$O/src/rtl/LASER310_TOP.v"
	grep -q "$O/own.hex" "$O/src/rtl/LASER310_TOP.v" || { echo "laser_t80: FAIL, the ROM's name is not there"; exit 1; }
fi
build() {   # name; the text is OUT/src with LASER310_TOP.v from OUT/name.v
	# shellcheck disable=SC2046
	verilator --binary --timing -j 4 -O3 --x-assign 1 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -DMISTER_DE25=1 -Irtl --top-module laser_t80_tb \
		--Mdir "$O/obj_$1" -o sim tb/de25/laser_t80_tb.sv tb/de25/laser_stubs.sv "$O/$1.v" \
		$(grep -v -e '/Laser310\.sv$' -e '/pll\.sv$' -e '/LASER310_TOP\.v$' "$O/src.f") "$O/core.v" > "$O/$1.build" 2>&1 ||
		{ grep '^%Error' "$O/$1.build" | head -20; echo "laser_t80: FAIL to build $1"; exit 1; }
}
T=$O/src/rtl/LASER310_TOP.v; fail=0
cp "$T" "$O/good.v"; build good
P=${PARTS:-boot vz1 vz3 hold1 hold3}
for p in $P; do "$O/obj_good/sim" +part="$p" > "$O/good.$p.log" 2>&1 & done
wait
for p in $P; do
	grep -E '^(ok|FAIL|DONE)' "$O/good.$p.log" || echo "FAIL $p said nothing"
	grep -q '^DONE' "$O/good.$p.log" || fail=1
done
if [ "${1:-}" = F ]; then
	sed 's/if (vz_wr) vz_hold <= 1.b1;/if (vz_wr) vz_hold <= 1'"'"'b0;/' "$T" > "$O/none.v"
	sed 's/else if (CLK == 4.d1) vz_hold/else vz_hold/' "$T" > "$O/one.v"
	for f in none one; do
		if cmp -s "$T" "$O/$f.v"; then echo "FAIL fault $f was not planted"; fail=1; continue; fi
		build "$f"
		for p in hold1 hold3; do "$O/obj_$f/sim" +part="$p" > "$O/$f.$p.log" 2>&1 & done
		wait
		if grep -h '^FAIL the CPU lost' "$O/$f.hold1.log" "$O/$f.hold3.log" | sed "s/^FAIL/ok   fault $f seen:/" | grep .; then :
		else echo "FAIL fault $f not seen"; fail=1; fi
	done
fi
if [ $fail = 0 ]; then echo "laser_t80: PASS"; else echo "laser_t80: FAIL"; exit 1; fi
