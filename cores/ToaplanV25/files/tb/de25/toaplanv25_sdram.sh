#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's SDRAM wrapper and controller on two strict chip models (toaplan_sdram_tb.sv), at the build's phase and at four sets
# of pad delays; the DE10 text beside it (same words, clocks per read shown); a sweep of the phase; planted faults that must fail.
# usage: tb/de25/toaplanv25_sdram.sh [READS]   (default 20000 a lane; 0: the faults only)   needs verilator; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/toaplanv25_sdram
C=rtl/vendor/ikautil_sdram
rm -rf "$O"; mkdir -p "$O"
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
fail=0
build() {   # NAME DIR-OF-CONTROLLER WRAPPER FLAGS...
	n=$1 c=$2 w=$3; shift 3
	verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -DSIMULATION -DTP_V25 "$@" "-I$c" --Mdir "$O/$n" --top-module toaplan_sdram_tb \
		rtl/toaplanv25/toaplan_profiles.sv rtl/toaplanv25/toaplan_rom_layout.sv rtl/toaplanv25/toaplan_rom_slot.sv rtl/toaplanv25/toaplan_gfx_slot.sv rtl/toaplanv25/t2_sdram_la.sv \
		"$c/ikautil_sdram.sv" "$w" tb/de25/toaplan_sdram_model.sv tb/de25/toaplan_sdram_tb.sv > "$O/$n.build" 2>&1 ||
		{ grep -m5 -A3 Error "$O/$n.build"; echo "FAIL toaplanv25_sdram: $n does not build"; exit 1; }
}
run() { n=$1; shift; "$O/$n/Vtoaplan_sdram_tb" "$@" 2>&1 | grep -v '^- ' > "$O/$n.log" || true; }
W=rtl/toaplanv25/toaplan_sdram.sv
build a5 $C $W -DMISTER_DE25
build de10 $C $W -GSTRICT=0
if [ "$N" != 0 ]; then
# R:SKEW:DC, ps: clock out + data in; pins behind the clock pin; clock pin behind the pins (de25/NOTES.md, "SDRAM")
for d in 1600:0:0 4300:1100:0 1600:0:1400 4300:0:1400; do
	IFS=: read -r r k c <<EOT
$d
EOT
	run a5 +n="$N" +seed=7 +ph="$PH" +r="$r" +skew="$k" +dc="$c"
	grep -E '^(CHIP|wrong|INFO|PASS|FAIL)' "$O/a5.log"; grep -q '^PASS' "$O/a5.log" || fail=1
done
run de10 +n="$N" +seed=7 +ph="$PH" +r=1600
grep -E '^(INFO refr|PASS|FAIL)' "$O/de10.log" | sed 's/^/DE10 text: /'
grep -q '^PASS' "$O/de10.log" || fail=1
for x in a5 de10; do grep '^LANE' "$O/$x.log" > "$O/$x.words"; done
if cmp -s "$O/a5.words" "$O/de10.words"; then echo "ok   both texts read the same words"; else echo "FAIL the two texts read different words"; fail=1; fi
echo "clocks per read, lanes 0 program, 1 samples, 2.. graphics: this board | DE10 text"
grep '^CLOCKS' "$O/a5.log" > "$O/a"; grep '^CLOCKS' "$O/de10.log" > "$O/b"; paste -d'|' "$O/a" "$O/b"
for d in 200:0:0 1600:0:0 4300:1100:0 1600:0:1400 4300:0:1400; do
	IFS=: read -r r k c <<EOT
$d
EOT
	w=
	for ph in 0 2000 4000 5000 6000 7000 7500 8000 8500 9000 9500 10000 10500 11000 11500 12000; do
		run a5 +n=400 +ph="$ph" +r="$r" +skew="$k" +dc="$c"
		if grep -q '^PASS' "$O/a5.log"; then w="$w $ph"; fi
	done
	echo "sweep, delays $d, phases that pass (ps):$w"
	case "$w " in *" 5000 "*) echo "FAIL the sweep does not tell phases apart"; fail=1 ;; esac
done
fi
fault() {   # NAME FILE(c controller, u table, w wrapper) WHAT SED [RUN ARGS]
	fn=$1 f=$2 what=$3 ex=$4; shift 4
	mkdir -p "$O/f_$fn"; cp $C/*.sv $C/*.svh "$O/f_$fn/"; cp $W "$O/f_$fn/wrapper.sv"
	case $f in c) t=ikautil_sdram.sv ;; u) t=ikautil_sdram_ucode.svh ;; *) t=wrapper.sv ;; esac
	cp "$O/f_$fn/$t" "$O/before"; sed -i -E "$ex" "$O/f_$fn/$t"
	if cmp -s "$O/before" "$O/f_$fn/$t"; then echo "FAIL fault $fn changes nothing"; fail=1; return; fi
	build "x_$fn" "$O/f_$fn" "$O/f_$fn/wrapper.sv" -DMISTER_DE25
	run "x_$fn" +n=2000 +ph="$PH" +r=1600 "$@"
	if grep -q '^FAIL' "$O/x_$fn.log"; then echo "ok   fault $fn ($what): $(grep -m1 -E '^(CHIP|wrong|FAIL)' "$O/x_$fn.log" | cut -c1-80)"
	else echo "FAIL fault $fn ($what) was not seen"; fail=1; fi
}
fault trfc u "the DE10's REFRESH of 6 clocks" 's/18.h01E05, 18.h01E00, 18.h01E00, 18.h01E00, 18.h01E00, 18.h01E00, 18.h00100/18'"'"'h01E05, 18'"'"'h01E00, 18'"'"'h01E00, 18'"'"'h01E00, 18'"'"'h01E00, 18'"'"'h00100, 18'"'"'h00000/; s/UC_tRFC = 7/UC_tRFC = 6/'
fault cap  w "the read taken a clock early" 's/\.CAP_DELAY\(CAP_DELAY\)/.CAP_DELAY(0)/'
fault init w "a start-up pause of 100 us" 's/\.INIT_PAUSE\(INIT_PAUSE\)/.INIT_PAUSE(8100)/'
fault mask c "a write's three spare beats not masked" "s/oe_mask \\? 2'b11 : 2'b00/2'b00/"
fault oe   c "write data not driven" 's/^( *)dq_oe +<= oe_any.*/\1dq_oe <= 1'"'"'b0;/'
fault refi w "a refresh every 12.3 us" "s/logic \\[8:0\\] refresh_count/logic [9:0] refresh_count/; s/refresh_count==9'd499/refresh_count==10'd999/"
[ "$fail" = 0 ] && echo "PASS toaplanv25_sdram" || { echo "FAIL toaplanv25_sdram"; exit 1; }
