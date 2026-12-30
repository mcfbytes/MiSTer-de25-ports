#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (appoooh_emu_tb.sv, appoooh_prog.py's made-up ROMs): the DE25 build's text with its macros beside
# the DE10 text with upstream's own video files from git, both games, plain and with the Scandoubler Fx. CPU bus, inputs, picture
# up to the scaler's input and sound must be the same on every clock. Both texts are built twice, with X as 0 and as 1; a run
# compares two builds with one X, and the core itself must not depend on it (the DE10 text's plain run with X as 1).
# usage: tb/de25/appoooh_emu.sh [faults]   (Verilator 5, git)   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/appoooh_emu; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Appoooh_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' Appoooh_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
UP=$(sed -n 's/.*VERILOG_FILE \([^ ]*\)$/\1/p' files.qip | tr -d '\r')
for f in arcade_video.v video_mixer.sv scandoubler.v hq2x.sv gamma_corr.sv video_freezer.sv; do git show "${BASE:-master}:sys/$f" > "$O/up/$f"; done
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
build() {   # NAME X MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign "$2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ns/1ps --top-module appoooh_emu_tb -I"$O" -I. -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $3 $4 $LINK tb/de25/appoooh_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL appoooh_emu: $1 does not build"; exit 1; }
}
for g in appoooh robowres; do python3 -I tb/de25/appoooh_prog.py "$O/$g.bin" $g 1; done
DE10() { build "$1" "$2" "-DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 -DTV80_REFRESH" "$UP $(ls "$O"/up/*)"; }
DE10 de10 0
run() { "$O/$1/sim" $3 > "$O/$2.log" 2>&1 < /dev/null || true; }
fail=0
# LABEL GAME ARGS DE10BUILD BUILD: the two builds beside each other
pair() {
	run "$4" "$4_$1" "+rom=$O/$2.bin $3"; run "$5" "$5_$1" "+rom=$O/$2.bin $3"
	for b in "$4" "$5"; do
		grep '^FAIL\|^PASS' "$O/${b}_$1.log" | sed "s/^/$1, $b: /"; grep -q '^PASS' "$O/${b}_$1.log" || { fail=1; grep -v "^SIG\|^- " "$O/${b}_$1.log" | tail -12; }
		grep '^SIG' "$O/${b}_$1.log" > "$O/$b.sig" || true
	done
	if [ "$(grep -c . "$O/$4.sig")" -gt 20 ] && cmp -s "$O/$4.sig" "$O/$5.sig"; then
		echo "ok   $1: alike at all $(grep -c . "$O/$4.sig") signatures, the last at clock $(tail -1 "$O/$4.sig" | cut -d' ' -f2)"
	else echo "FAIL $1: the texts differ from: $(diff "$O/$4.sig" "$O/$5.sig" | sed -n 2p)"; fail=1; fi
}
if [ "${1:-}" = faults ]; then
	while IFS='~' read -r name file expr; do
		sed "$expr" "$file" > "$O/fault.sv"
		if cmp -s "$file" "$O/fault.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		build fault 0 "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|;s|^de25/\.\./|&|")"
		run fault fault "+rom=$O/robowres.bin +index=1 +frames=3"; run de10 de10_f "+rom=$O/robowres.bin +index=1 +frames=3"
		grep '^SIG' "$O/fault.log" > "$O/a" || true; grep '^SIG' "$O/de10_f.log" > "$O/b"
		if cmp -s "$O/a" "$O/b"; then echo "FAIL fault $name: not seen"; fail=1; else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-40)"; fi
	done <<'EOF2'
blank~de25/../rtl/appoooh_video.sv~s/^   line_ok<=valid.*/   line_ok<=1;/
line_we~de25/../rtl/appoooh_video.sv~s/^ wire line_we=!reset&&!line_start&&/ wire line_we=!reset\&\&/;s/(layer||raw!=0))||(/(layer||raw!=1))||(/
page~de25/rtl/appoooh_memory_a5.sv~s/4'd5+{2'b00,cpu_bank/4'd5+{2'b00,1'b0/
m1~de25/rtl/appoooh_memory_a5.sv~s/cpu_m1_q<=cpu_m1_n/cpu_m1_q<=1'b1/
gap~de25/rtl/appoooh_memory_a5.sv~s/pen_high<=pen_addr\[8\]&&!robowres_mode/pen_high<=pen_addr[8]/
EOF2
	[ $fail = 0 ] && echo "PASSED: appoooh_emu faults, 5 seen" || { echo "FAILED: appoooh_emu faults"; exit 1; }
	exit 0
fi
build de25 0 "$D" "$A5"
DE10 de10x 1
build de25x 1 "$D" "$A5"
pair plain appoooh "+frames=5" de10 de25
pair plain_x appoooh "+frames=5" de10 de10x
pair turned_hq2x robowres "+index=1 +frames=3 +rot=1 +fx=1" de10 de25
pair turned_crt appoooh "+frames=3 +rot=1 +fx=3" de10x de25x
pair robowres robowres "+index=1 +frames=6 +rot=1" de10x de25x
# the controls
run de25 c1 "+rom=$O/appoooh.bin +frames=3 +nopad"; grep -q '^FAIL each pad' "$O/c1.log" && echo "ok   control: no pad sent is seen" || { echo "FAIL control: pads"; fail=1; }
run de25 c2 "+rom=$O/appoooh.bin +short=1"; grep '^PASS\|^FAIL' "$O/c2.log" | sed 's/^/control: /'; grep -q '^PASS' "$O/c2.log" || fail=1
run de25 c3 "+rom=$O/appoooh.bin +frames=4 +rot=1 +fx=1 +tw=72"; grep -q '^FAIL no dot of the turned' "$O/c3.log" && echo "ok   control: the plain DDR port (72 ns) loses dots with HQ2x" || { echo "FAIL control: the plain port"; fail=1; }
[ $fail = 0 ] && echo "PASSED: appoooh_emu" || { echo "FAILED: appoooh_emu"; exit 1; }
