#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (toaplan_emu_tb.sv, toaplan_prog.py's made-up programs), beside the DE10 text with upstream's files from git.
#   eq      this board's text with the DE10's REFRESH length: the 68000's pins, sound and picture must be the DE10 text's on every clock
#   de25    this board's text as built, on strict SDRAM chips: the picture, the turned picture's DDR words, and the order of bus cycles
#   stall   how long the DDR may stand still before dots of the turned picture are lost, both texts
#   faults  edits of this board's text that must be seen
# Both sides' copies of the ROM loader take 128 KB instead of a game's length; the rest of the ROM and all graphics are what the chip
# model returns for a word never written: a hash of its address.
# usage: tb/de25/toaplanv25_emu.sh [eq|de25|stall|faults]   (Verilator 5, git)   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/toaplanv25_emu; mkdir -p "$O"; O=$(cd "$O" && pwd)
rm -rf "$O/up" "$O/new"; mkdir -p "$O/up" "$O/new"
B=${BASE:-master}; Q=ToaplanV25_DE25.qsf; TOP=ToaplanV25.sv; CTL=rtl/vendor/ikautil_sdram; LAYOUT=rtl/toaplanv25/toaplan_rom_layout.sv
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' $Q)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' $Q | grep -v SYNTHESIS)
LIST=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip | sed 's|^de25/\.\./||')
UP=
for f in $LIST; do case $f in de25/*) ;; *) mkdir -p "$O/up/$(dirname "$f")"; git show "$B:$f" > "$O/up/$f"; UP="$UP $O/up/$f" ;; esac; done
for f in $(git ls-tree -r --name-only "$B" -- rtl | grep -E '\.(svh|vh|mem|hex)$'); do mkdir -p "$O/up/$(dirname "$f")"; git show "$B:$f" > "$O/up/$f"; done
short() { sed -i -E "s/(BATSUGUN, toaplan_profiles::DOGYUUN: return )24'h6c0000/\\124'h020000/" "$1/$LAYOUT"; grep -q "24'h020000" "$1/$LAYOUT" || { echo "FAIL toaplanv25_emu: the loader's length was not found"; exit 1; }; }
short "$O/up"
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
[ -f "$O/up/sys/math.sv" ] || git show "$B:sys/math.sv" > "$O/up/sys/math.sv"
# upstream's video_mixer.sv declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and
# shows black. The DE10 side's copy has the three nets declared outside.
sed -i -E 's/\r$//; s/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' "$O/up/sys/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/sys/video_mixer.sv")" = 6 ] || { echo "FAIL toaplanv25_emu: video_mixer.sv's nets were not found"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I tb/de25/toaplan_prog.py "$O"

# NAME ROOT MACROS FILES
build() {
	n=$1 rt=$2 m=$3; shift 3; echo "$rt" > "$O/$n.root"
	find "$rt/rtl" -name '*.mem' -exec cp {} "$rt/" \;      # the 68000's microcode, which Quartus finds by its search path
	# shellcheck disable=SC2086
	(cd "$rt" && verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ns/1ps --top-module toaplan_emu_tb "-I$O" -Irtl/vendor/nuv35/v35 -Irtl/vendor/fx68k -Irtl/vendor/ikautil_sdram -Irtl/toaplanv25 -Irtl/vendor/jt6295/hdl "-I$HERE" "-I$HERE/sys" "-I$HERE/sys/de25" \
		--Mdir "$O/$n" -o sim -DGAP="$GAP" -DTP_V25 $m "$@" $(for f in $LINK; do echo "$HERE/$f"; done)  "$HERE/tb/de25/toaplan_sdram_model.sv" \
		"$HERE/tb/de25/toaplan_emu_models.sv" "$HERE/tb/de25/toaplan_emu_tb.sv") > "$O/$n.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$n.build" | head -40; echo "FAIL toaplanv25_emu: $n does not build"; exit 1; }
}
HERE=$PWD
# a copy of this board's text to build from, the loader's length cut
tree() { rm -rf "${O:?}/$1"; mkdir -p "$O/$1"; for f in $LIST; do mkdir -p "$O/$1/$(dirname "$f")"; cp "$f" "$O/$1/$f"; done
	for f in $(git ls-files rtl | grep -E '\.(svh|vh|mem|hex)$'); do mkdir -p "$O/$1/$(dirname "$f")"; cp "$f" "$O/$1/$f"; done; short "$O/$1"; }
NEW=$(echo "$LIST" | grep -v '^sys/math.sv$')
new() { tree "$1"; if [ -n "${2:-}" ]; then cp "$O/$1/$2" "$O/before"; sed -i -E "$3" "$O/$1/$2"; if cmp -s "$O/before" "$O/$1/$2"; then echo "FAIL $1: the edit changes nothing"; exit 1; fi; fi
	# shellcheck disable=SC2086
	build "b_$1" "$O/$1" "$D -DROTM=emu.rotation" $(for f in $NEW; do echo "$O/$1/$f"; done) "$HERE/sys/de25/sync_fix.sv" "$HERE/sys/math.sv"
	# verilator looks a name up in its -I list first: make sure that no file of the core came from the repository itself
	if tr ' ' '\n' < "$O/b_$1/Vtoaplan_emu_tb__ver.d" | grep -E "^$HERE/(rtl|de25/rtl|$TOP)"; then echo "FAIL toaplanv25_emu: $1 was not built from its own copy"; exit 1; fi; }
# LABEL BUILD ARGS
run() { l=$1 b=$2; shift 2; (cd "$(cat "$O/$b.root")" && "$O/$b/sim" "$@") > "$O/$l.log" 2>&1 < /dev/null || true; }
show() { grep -E '^(FAIL|PASS|INFO|CHIP|STATE)' "$O/$1.log" | sed "s/^/$1: /"; grep -q '^PASS' "$O/$1.log" || { fail=1; grep -v '^SIG\|^BUS\|^ROT\|^- ' "$O/$1.log" | tail -12; }; }
same() {   # WHAT PATTERN LOG LOG
	grep -E "$2" "$O/$3.log" > "$O/s1" || true; grep -E "$2" "$O/$4.log" > "$O/s2" || true
	if [ -s "$O/s1" ] && cmp -s "$O/s1" "$O/s2"; then echo "ok   $1: alike, $(wc -l < "$O/s1") signatures"
	else echo "DIFF $1: $(diff "$O/s1" "$O/s2" | grep -c '^<') of $(wc -l < "$O/s1") differ, from: $(diff "$O/s1" "$O/s2" | sed -n 2p | cut -c1-110)"; return 1; fi
}
fail=0
WHAT=${1:-eq}
# shellcheck disable=SC2086
de10() { build de10 "$O/up" "-DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 -GSTRICT=0" $UP $([ -f "$O/up/sys/math.sv" ] && echo "$O/up/sys/math.sv"); }
case $WHAT in
eq)	de10; new eqt "$CTL/ikautil_sdram_ucode.svh" 's/ifdef MISTER_DE25/ifdef NEVER/'
	for x in '+st=0' '+st=4'; do rom=v25.bin bd=0;
		run de10 de10 "+rom=$O/$rom" "+board=$bd" $x & run eq b_eqt "+rom=$O/$rom" "+board=$bd" $x; wait
		show de10
		# the DE10's REFRESH breaks this chip's tRFC, as it must; nothing else may fail, and the run must reach its end
		grep '^FAIL' "$O/eq.log" | grep -v "SDRAM's limits\|^FAIL toaplan_emu, " && fail=1
		grep -q "^FAIL the SDRAM's limits" "$O/eq.log" && grep -q '^FAIL toaplan_emu, ' "$O/eq.log" || { echo "FAIL $rom $x: the DE10's refresh was not seen, or no end"; fail=1; }
		same "$rom $x, every clock" '^SIG' de10 eq || fail=1; same "$rom $x, picture" '^PIC' de10 eq || fail=1
		same "$rom $x, turned picture's DDR words" '^ROT' de10 eq || fail=1; same "$rom $x, upload" '^UP' de10 eq || fail=1
	done ;;
de25)	de10; new asis
	for x in '+st=0' '+st=4'; do rom=v25.bin bd=0;
		run de10 de10 "+rom=$O/$rom" "+board=$bd" $x & run de25 b_asis "+rom=$O/$rom" "+board=$bd" $x; wait
		show de10; show de25
		for w in PIC ROT BUS UP; do same "$rom $x, $w" "^$w" de10 de25 || true; done
	done ;;
stall)	# how long the DDR may stand still: DE10 text and this board's, a stall of SHUT us in every 20
	de10; new asis; rom=v25.bin bd=0
	st=4; for us in 2 4 8 10 14; do
		run st1 de10 "+rom=$O/$rom" "+board=$bd" +st=$st +save=0 +frames=5 "+shut=${us}000000" & run st2 b_asis "+rom=$O/$rom" "+board=$bd" +st=$st +save=0 +frames=5 "+shut=${us}000000"; wait
		for l in st1 st2; do echo "options $st, $us us of 20, $([ $l = st1 ] && echo 'DE10 text' || echo 'this board'): $(grep 'turned picture:' $O/$l.log | cut -c1-90)"; done
	done ;;
faults)	rom=v25.bin bd=0
	while IFS='~' read -r name file expr args; do
		new "f_$name" "$file" "$expr"
		run fault "b_f_$name" "+rom=$O/$rom" "+board=$bd" $args
		if grep -qE '^FAIL|did not converge' "$O/fault.log"; then echo "ok   fault $name: $(grep -m1 -E '^FAIL|converge' "$O/fault.log" | cut -c1-120)"; else echo "FAIL fault $name was not seen"; fail=1; fi
		rm -rf "$O/b_f_$name"
	done <<'EOF'
hold~rtl/toaplanv25/toaplan_state_ddr.sv~s/&& !slot_held;/;/~+frames=4
loop~rtl/toaplanv25/toaplan_state_ddr.sv~s/video_valid && !slot_held;/video_valid \&\& !slot_held \&\& !ddr_busy;/~+save=0 +frames=4
lost~ToaplanV25.sv~s/DDRAM_BUSY.rotate_busy./DDRAM_BUSY(1'b0)/~+save=0 +frames=5 +shut=10000000
EOF
	;;
esac
[ $fail = 0 ] && echo "PASSED: toaplanv25_emu $WHAT" || { echo "FAILED: toaplanv25_emu $WHAT"; exit 1; }
