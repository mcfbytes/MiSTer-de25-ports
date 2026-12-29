#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (sgb_emu_tb.sv): SGB.sv and everything under it as SGB_DE25.qsf builds it, both CPUs on
# programs of the bench's own, a PAL switch in play; then two planted faults in the SDRAM controller.
# usage: tb/de25/sgb_emu.sh   env: DE25_TB_OUT (default tb/out/de25; runs sgb_elab.sh first), SGB_EMU_US (default 6000)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$T/emu"; T=$(cd "$T" && pwd); O=$T/emu
[ -s "$T/elab/files_v" ] || sh tb/de25/sgb_elab.sh
python3 -I tb/de25/sgb_emu_rom.py "$O/bios.hex"
python3 -I tb/de25/sgb_gb_rom.py "$O/rom.hex" "$O/boot.hex" short
# the core's files of the elaboration, less the shell, its stand-ins and hps_io
grep -vE 'hps_subsys_bfm|/stubs.sv|/plls.sv|/ascal_wrap.sv|^sys/|^\./sys/|de25_top|sys/hps_io|/sys/' "$T/elab/files_v" > "$O/files"
V="sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/de25/de25_sdram_clk.sv"
build() { # NAME CONTROLLER
	sed "s#^.*sdram_a5.sv#$2#" "$O/files" > "$O/files_$1"
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing -j 4 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD \
		--timescale 1ps/1ps --top-module sgb_emu_tb -I. -I"$T/elab" -Isys -Isys/de25 --Mdir "$O/$1" -o sim $(cat "$T/elab/args") \
		tb/de25/sgb_emu_tb.sv tb/de25/sgb_clk_models.sv tb/de25/sgb_sdram_model.sv $V $(cat "$O/files_$1") > "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -n 30; return 1; }
}
sim() { "$O/$1/sim" +bios="$O/bios.hex" +rom="$O/rom.hex" +boot="$O/boot.hex" +us="${SGB_EMU_US:-6000}" +speed="$2" > "$O/$1_$2.log" 2>&1 || :; grep -q '^PASS' "$O/$1_$2.log"; }
fails=0; nf=0
build good de25/rtl/sdram_a5.sv || { echo "FAILED: sgb_emu does not build"; exit 1; }
for s in 0 1 2; do
	if sim good $s; then echo "ok   speed setting $s:"; else echo "FAIL speed setting $s:"; fails=$((fails + 1)); fi
	grep -v '^- ' "$O/good_$s.log" | head -n 20 | sed 's/^/       /'
done
while IFS='|' read -r name expr; do
	nf=$((nf + 1)); sed "$expr" de25/rtl/sdram_a5.sv > "$O/f_$name.sv"
	! cmp -s de25/rtl/sdram_a5.sv "$O/f_$name.sv" || { echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; }
	build "f_$name" "$O/f_$name.sv" || { echo "FAIL fault $name: does not build"; fails=$((fails + 1)); continue; }
	sim "f_$name" 0 || :
	if grep '^wrong' "$O/f_${name}_0.log" | grep -q 'BIOS [1-9]\|cartridge [1-9]'; then echo "ok   fault $name: caught ($(grep '^wrong' "$O/f_${name}_0.log"))"
	else echo "FAIL fault $name: no wrong byte seen"; fails=$((fails + 1)); fi
done <<'F'
wrong_word|s@v0 & (ch0_addr\[24:1\] == a0\[24:1\])@v0 \& (ch0_addr[24:5] == a0[24:5])@
stale_ch1|s/if (~h1) p1 <= 1'b1/if (~h1 \& ch1_addr[4]) p1 <= 1'b1/
F
[ $fails -eq 0 ] && echo "PASSED: sgb_emu, $nf planted faults caught" || { echo "FAILED: sgb_emu ($fails)"; exit 1; }
