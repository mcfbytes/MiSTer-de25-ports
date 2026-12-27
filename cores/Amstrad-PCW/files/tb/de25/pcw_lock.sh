#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core clock for clock, this board's text against upstream's (tb/de25/pcw_lock_tb.sv): a Z80 program of our own
# (pcw_lock.py) takes the boot code's place and uses the RAM in all banks, CPC paging, the picture's modes, both sound cards, the
# mice, joysticks, keys, printer and both disks. The Z80's bus, picture, sound and disk requests must be the same at every clock.
# usage: tb/de25/pcw_lock.sh [MS [SPEED [MEM [MODEL [SCALE [SEED [OWN]]]]]]]   SPEED 0 to 3, 4: changing; MEM 0 to 3: 256K to 2MB;
#           OWN 1: upstream's machine keeps its own SDRAM controller (only 4 MHz can agree); 0: both have this board's
#        tb/de25/pcw_lock.sh F [the same]   planted faults in this board's text, each must be seen (SPEED 1: one of them is 8 MHz's)
# env: DE25_TB_OUT, DE25_TB_BASEDIR (a directory with upstream's PCW.sv and rtl/; else git archive 08fe13c). TRACE=N
#      prints N accesses to the disk controller. Needs verilator 5, GHDL
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pcw_lock.XXXXXX"); O=$(cd "$O" && pwd)
FA=; [ "${1:-}" != F ] || { FA=1; shift; }
MS=${1:-100}; SP=${2:-0}; ME=${3:-3}; MO=${4:-0}; SC=${5:-0}; SEED=${6:-1}; OWN=${7:-0}
UP=${DE25_TB_BASEDIR:-$O/base}
[ -n "${DE25_TB_BASEDIR:-}" ] || { mkdir -p "$UP"; git archive 08fe13c PCW.sv rtl | tar -x -C "$UP"; }
# the Z80 as one netlist for both: upstream's VHDL is this board's
F=; mkdir -p "$O/s" "$O/g"
for f in $(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip); do
	LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$O/s/$(basename "$f")"; F="$F $O/s/$(basename "$f")"
	cmp -s "$f" "$UP/${f#de25/../}" || { echo "FAILED: pcw_lock, $f is not upstream's"; exit 1; }
done
# shellcheck disable=SC2086
ghdl --synth --std=93c -fsynopsys -fexplicit -frelaxed --latches --workdir="$O/g" --out=verilog $F -e T80pa > "$O/T80pa.nl" 2> "$O/ghdl.log" \
	|| { grep error "$O/ghdl.log" | head; echo "FAILED: pcw_lock, no netlist"; exit 1; }
sed 's/\\\([A-Za-z0-9_]*\)\.\([A-Za-z0-9_]*\) /\1__\2 /g; s/^module [Tt]80[Pp][Aa]\b/module T80pa_nl/' "$O/T80pa.nl" > "$O/T80pa.vg"
python3 -B -I tb/de25/pcw_lock.py "$O" "$UP"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
{ echo '`define MISTER_DE25 1'; sed 's/^module sdram\r*$/module sdram_a5/' de25/rtl/sdram_a5.sv; echo '`undef MISTER_DE25'; } > "$O/up/rtl/sdram_a5.sv"
# both texts get the shared video files as this board reads them
SYS=
for x in sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv; do
	{ echo '`define MISTER_DE25 1'; cat "$x"; } > "$O/$(basename "$x")"; SYS="$SYS $O/$(basename "$x")"
done
printf '`undef MISTER_DE25\n' > "$O/undef.sv"
build() { # NAME, then the macros and the core's files
	bn=$1; shift
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 +1364-2005ext+vg -Wno-fatal -Wno-lint -Wno-style --top-module pcw_lock_tb -Mdir "$O/$bn" \
		-I"$O" -I. -Isys tb/de25/pcw_lock_tb.sv "$O/hps_io.sv" $SYS ${UNDEF:-} "$@" "$O/T80pa.sv" "$O/T80pa.vg" > "$O/$bn.log" 2>&1 \
		|| { grep -A4 '^%Error' "$O/$bn.log" | head -40; echo "FAILED: pcw_lock, $bn did not build"; return 1; }
}
de25() { # NAME DIRECTORY
	build "$1" -DMISTER_DE25=1 tb/de25/pcw_ram_model.sv de25/rtl/sdram_a5.sv de25/rtl/pll.sv sys/de25/de25_rst_sync.sv $(find "$2" -name '*.sv' -o -name '*.v' | sort)
}
run() { "$O/$1/Vpcw_lock_tb" +ram="$O/ram.hex" +ms="$MS" +speed="$SP" +mem="$ME" +model="$MO" +scale="$SC" +seed="$SEED" +own="$OWN" +trace="${TRACE:-0}" > "$O/$1.run" 2>&1 || :
	grep '^LOCK' "$O/$1.run" > "$O/$1.lock" || :; }
up=$(find "$O/up" -name '*.sv' -o -name '*.v' | sort)
if [ "$OWN" = 1 ]; then up=$(echo "$up" | grep -v sdram_a5); M=-DPCW_OWN_SDRAM; else up=$(echo "$up" | grep -v 'rtl/sdram\.sv'); M=-DPCW_A5_SDRAM; fi
# shellcheck disable=SC2086
UNDEF=$O/undef.sv build up $M $up & a=$!
de25 de25 "$O/a5" & b=$!
wait $a; wait $b
run up & a=$!; run de25 & b=$!; wait $a; wait $b
W="$MS ms, speed $SP, memory $ME, model $MO, scale $SC, seed $SEED, own SDRAM controller $OWN"
fail=0; k=$(wc -l < "$O/de25.lock")
for x in up de25; do grep -h '^COUNT\|^FAIL\|^TRACE' "$O/$x.run" | sed "s/^/$x: /"; grep -q '^PASS' "$O/$x.run" || { fail=1; tail -n 3 "$O/$x.run"; }; done
if [ "$k" -ge $((MS * 9 / 10)) ] && cmp -s "$O/up.lock" "$O/de25.lock"; then echo "ok   $W: $k sums of 65536 clocks the same"
else fail=1; echo "FAIL $W: $k sums; the first that differs:"; diff "$O/up.lock" "$O/de25.lock" | head -4; fi
n=0
if [ -n "$FA" ] && [ $fail = 0 ]; then
	fault() { # NUMBER NAME FILE EXPRESSION
		mkdir -p "$O/p$1"; cp -r "$O/a5/." "$O/p$1/"; sed "$4" "$O/a5/$3" > "$O/p$1/$3"
		if cmp -s "$O/a5/$3" "$O/p$1/$3"; then echo "FAIL fault $2: the edit matched nothing"; return; fi
		de25 "f$1" "$O/p$1" || return 0
		run "f$1"
		if [ "$(wc -l < "$O/f$1.lock")" -lt 1 ]; then echo "FAIL fault $2: did not run"
		elif cmp -s "$O/up.lock" "$O/f$1.lock"; then echo "FAIL fault $2: not seen"
		else echo "ok   fault $2: $(diff "$O/up.lock" "$O/f$1.lock" | grep '^[<>]' | sort -k3,3n -k1,1 -s | head -2 \
			| awk 'NR==1{split($0,a)} NR==2{s="sum " $3 " differs in"; split("bus picture sound disk sdram",w); for(i=4;i<=8;i++) if($i!=a[i]) s=s " " w[i-3]; print s}') $(grep -h -m1 '^FAIL' "$O/f$1.run" || :)"; fi
	}
	while IFS='~' read -r name file expr; do
		n=$((n + 1)); fault $n "$name" "$file" "$expr" > "$O/fault$n" 2>&1 & [ $((n % 4)) != 0 ] || wait
	done <<'EOF'
boot_address~rtl/pcw_core.sv~s/dn_addr = {9'd0, boot_addr};/dn_addr = {9'd1, boot_addr};/
ready_undriven~rtl/pcw_core.sv~s/^        \.ready(sdram_ready)$/        .ready()/
track_offsets~rtl/u765.sv~s/addr}\] <= image_track_offsets_out;/addr}] <= image_track_offsets_out + 1'd1;/
second_card~rtl/pcw_core.sv~s/^    \.q(dk_out2),/    .q(),/
keyboard_bit~rtl/key_joystick.sv~s/^wire  \[6:0\] dxp = fxp\[9:3\];/wire  [6:0] dxp = fxp[8:2];/
bleeper_period~rtl/bleeper.sv~s/cnt <= clkdivider;/cnt <= clkdivider - 1'd1;/
upstream_disk_bus~rtl/pcw_core.sv~s/fdc_slow   = |overclock;/fdc_slow   = overclock[1];/
flyback_bit~rtl/pcw_core.sv~s/portF8 = {1'b0,frame_flyback,/portF8 = {1'b0,1'b0,/
EOF
	wait
	for i in $(seq $n); do cat "$O/fault$i"; grep -q '^ok' "$O/fault$i" || fail=1; done
fi
[ $fail = 0 ] && echo "PASSED: pcw_lock, $W${FA:+, $n planted faults seen}" || { echo "FAILED: pcw_lock"; exit 1; }
