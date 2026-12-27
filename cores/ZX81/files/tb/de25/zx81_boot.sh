#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# ZX81.sv's emu with the real ROM, built twice from the same tree, under a stub hps_io (zx81_boot_tb.sv): as the DE10 reads
# it (rtl/dpram.v on a model of altsyncram; upstream's text with its declarations moved up, zx81_de10.py) and as the DE25
# does (dpram_a5.sv on ram_a5.sv). Each run boots the ZX81 to its K cursor, loads made-up .p, .col and .chr files with
# LOAD "", and reads what the program found (zx81_files.py); then the ZX80 boots and loads an .o file. A hash of the buses,
# the picture and the sound at every clock must be the same in both.
# Planted faults: the clock enables' counter gets its initial value on every clock, as Quartus Prime Pro does with upstream's
# text (no cursor may appear); a wrong byte in the load patch (no file may load).
# Both builds use the T80 of de25/rtl/ (GHDL refuses upstream's), so this says nothing of those copies' edits.
# usage: tb/de25/zx81_boot.sh   (needs GHDL 4 and Verilator 5; about 800 million clocks in all)
# env:   DE25_TB_OUT; ARMS (default "de25 de10 count patch"): only these are built and run. The verdict needs all four of the
#        present files: a call that leaves some to do says so and ends with 3. The ROM is Sinclair's: run it on your own PC.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/zx81_boot
mkdir -p "$O"; O=$(cd "$O" && pwd)
ARMS=${ARMS:-de25 de10 count patch}
SUM=$(cat ZX81.sv rtl/*.v rtl/*.sv rtl/*.mif rtl/T80/*.vhd de25/rtl/* sys/*.sv sys/*.v sys/*.vh tb/de25/zx81_boot* tb/de25/zx81_files.py \
	tb/de25/zx81_de10.py tb/de25/zx81_stubs.sv tb/de25/zx81_vhdl.sh | sha256sum | cut -c1-16)
for a in $ARMS; do rm -f "$O/$a.txt" "$O/$a.log" "$O/$a.sum"; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -I tb/de25/zx81_files.py "$O"
sh tb/de25/zx81_vhdl.sh "$O"
SYS="sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv"
# Both builds take the shared video files in their DE25 form: with the macro off, Verilator gives video_mixer's R_in, declared
# in a generate block, no driver (a black picture) and refuses hq2x's Result; Quartus Standard takes both.
# shellcheck disable=SC2086
{ echo '`define MISTER_DE25'; cat $SYS; echo '`undef MISTER_DE25'; } > "$O/video.v"
build() { # NAME, then the defines and files that differ
	n=$1; shift
	case " $ARMS " in *" $n "*) ;; *) return 0;; esac
	rm -rf "${O:?}/${n:?}"; mkdir -p "$O/$n"
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 -CFLAGS -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-BLKANDNBLK \
		--top-module tb --Mdir "$O/$n/obj" "-DZX_HEX=\"$O/rom.hex\"" -I"$O" -I. -Isys "$@" tb/de25/zx81_boot_tb.sv tb/de25/zx81_stubs.sv \
		rtl/keyboard.sv "$O/video.v" "$O/core.v" > "$O/$n/build.log" 2>&1 ||
		{ grep -m20 '%Error' "$O/$n/build.log" || tail -20 "$O/$n/build.log"; echo "zx81_boot: FAIL, $n does not build"; fail=1; }
}
once() { [ "$(grep -cF "$2" "$1")" = "$3" ] || { echo "zx81_boot: FAIL, $1 has not $3 of: $2"; exit 1; }; }
python3 -I tb/de25/zx81_de10.py "$O"
sed "s/^\tcounter <= counter + 1'd1;/\tcounter <= 5'd0 + 1'd1;/" ZX81.sv > "$O/count.sv"; once "$O/count.sv" "counter <= 5'd0 + 1'd1;" 1
sed "s/2: patch_q = 8'h30;/2: patch_q = 8'h00;/" ZX81.sv > "$O/patch.sv"; once "$O/patch.sv" "2: patch_q = 8'h00;" 1
A5="-DMISTER_DE25 -DMISTER_LW de25/rtl/pll.sv de25/rtl/ram_a5.sv de25/rtl/dpram_a5.sv rtl/ym2149.sv"
fail=0
# the DE25 text first: a build that fails is reported, and the others still run
# shellcheck disable=SC2086
build de25 $A5 ZX81.sv
# shellcheck disable=SC2086
build count $A5 "$O/count.sv"
# shellcheck disable=SC2086
build patch $A5 "$O/patch.sv"
build de10 -DZX_DE10 "$O/de10.sv" "$O/de10_ym2149.sv" rtl/dpram.v
run() { # NAME
	case " $ARMS " in *" $1 "*) ;; *) return 0;; esac
	[ -x "$O/$1/obj/Vtb" ] || { : > "$O/$1.log"; return 0; }
	"$O/$1/obj/Vtb" ${BOOT:+"+boot=$BOOT"} "+d=$O" "+trace=$O/$1.txt" > "$O/$1.log" 2>&1 || true
	grep -q '^END' "$O/$1.log" || { echo "zx81_boot $1: FAIL, the run did not end"; tail -5 "$O/$1.log"; fail=1; }
	echo "$SUM" > "$O/$1.sum"
}
run de25; run de10; run count; run patch
for n in de25 de10 count patch; do
	[ "$(cat "$O/$n.sum" 2>/dev/null)" = "$SUM" ] || { echo "zx81_boot: $ARMS done; $n is still to be run with these files"; exit 3; }
done
for n in de25 de10; do
	echo "$n:"; grep -E '^(ok|FAIL|END|  [0-9a-f]{4}:)' "$O/$n.log" || true
	grep -q '^END .* 0 failures$' "$O/$n.log" || fail=1
	[ "$(grep -c '^ok' "$O/$n.log" || true)" = 5 ] || fail=1
done
lines=$(grep -c '^H' "$O/de25.txt" 2>/dev/null || true)
if [ "${lines:-0}" -gt 150 ] && [ -s "$O/de10.txt" ] && cmp "$O/de10.txt" "$O/de25.txt"; then echo "the two builds agree at every clock ($lines hashes)"
else echo "FAIL the two builds differ; run both again with +from=N +to=N over the first different hash"; fail=1; fi
grep -q '^FAIL cursor' "$O/count.log" || { echo "FAIL the planted fault in the counter was not seen"; fail=1; }
grep -q '^FAIL load' "$O/patch.log" || { echo "FAIL the planted fault in the load patch was not seen"; fail=1; }
[ $fail = 0 ] && echo "zx81_boot: PASS" || { echo "zx81_boot: FAIL"; exit 1; }
