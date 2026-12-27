#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The PET2001 port's simulations and its elaboration. Results: de25/NOTES.md.
#   ram     de25/rtl/pet_ram_a5.sv, pet_drive_ram_a5.sv: contents and read delays. Control: one clock less must fail
#   tape    ddram_a5.sv with the tape player: random BUSY, 5 to 200 clocks of latency. Control: requests lost while BUSY
#   side    a side change with unsaved data (ieeedrv_step.sv, ieeedrv_track.sv). Control: hd used at once, as upstream does
#   emu     the whole core without the shell: BASIC, a directory, a SAVE, on a 4040 and an 8250. Control: PAUSE_CTL(0).
#           Takes upstream's releases/Empty.d64 and .d82 out of git; about a quarter of an hour for each arm: 4040 8250 lane late control
#   top     elaborates de25_top with PET2001_DE25.qsf's macros and files (Verilator); reads emu as IEEE 1800 (yosys, slang)
# usage: sh tb/de25/pet_bench.sh ram|tape|side|emu [ARM]|top|all    env: DE25_TB_OUT (default tb/out/de25)
# needs: verilator 5; ghdl for emu and top; yosys with slang for top
set -eu
cd "$(dirname "$0")/../.."
ROOT=$PWD; T=$ROOT/tb/de25
O=${DE25_TB_OUT:-tb/out/de25}/pet; mkdir -p "$O"; O=$(cd "$O" && pwd)
need() { for t in "$@"; do command -v "$t" >/dev/null || { echo "pet_bench.sh: needs $t" >&2; exit 2; }; done; }
fail=0
expect() { # PASS|FAIL OUTPUT-FILE WHAT
	grep '^PASS\|^FAIL' "$2" | sed "s/^/$3: /"
	r=$(grep -c "^$1" "$2" || :)
	[ "$r" -ge 1 ] || { echo "WRONG: $3 should give $1"; tail -5 "$2"; fail=1; }
}
build() { # NAME TOP FILES...   -> $O/NAME/sim
	n=$1 top=$2; shift 2; rm -rf "${O:?}/$n"; mkdir -p "$O/$n"
	verilator --binary --timing -j 1 -O3 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DMISTER_DE25=1 $DEFS \
		--top-module "$top" -Mdir "$O/$n" -o sim -I"$O" -I"$ROOT" -I"$ROOT/sys" "$@" > "$O/$n/build.log" 2>&1 ||
		{ grep -m5 -A3 '%Error' "$O/$n/build.log"; echo "FAILED: pet_bench, $n did not build"; exit 1; }
}
plant() { # IN OUT FROM TO...   exact text, once each
	python3 -I - "$@" <<'PYEOF'
import sys
s = open(sys.argv[1]).read()
for a, b in zip(sys.argv[3::2], sys.argv[4::2]):
    if s.count(a) != 1: sys.exit('FAIL plant: %d times: %s' % (s.count(a), a))
    s = s.replace(a, b)
open(sys.argv[2], 'w').write(s)
PYEOF
}
netlist() {
	need ghdl; mkdir -p "$O/ws"
	ghdl -a --std=08 -frelaxed -fsynopsys --work=work --workdir="$O/ws" rtl/t65/T65_Pack.vhd rtl/t65/T65_ALU.vhd rtl/t65/T65_MCode.vhd rtl/t65/T65.vhd
	ghdl --synth --std=08 -frelaxed -fsynopsys --work=work --workdir="$O/ws" --out=verilog t65 > "$O/t65_nl.v" 2> "$O/t65_nl.err"
}
DEFS=
R="de25/rtl/ram_a5.sv de25/rtl/pet_ram_a5.sv"

ram() {
	python3 -I -c "print('\n'.join('%02x' % ((i * 37 + 11) & 255) for i in range(256)))" > "$O/ram_tb.hex"
	build ram pet_ram_tb $R de25/rtl/pet_drive_ram_a5.sv "$T/pet_lib.sv" "$T/pet_ram_tb.sv"
	(cd "$O" && ram/sim) > "$O/ram.log"; expect PASS "$O/ram.log" ram
	plant de25/rtl/pet_drive_ram_a5.sv "$O/ram_bad.sv" 'always @(posedge clock_a) q_a <= q;' 'always @* q_a = q;'
	build ram_c pet_ram_tb $R "$O/ram_bad.sv" "$T/pet_lib.sv" "$T/pet_ram_tb.sv"
	(cd "$O" && ram_c/sim) > "$O/ram_c.log"; expect FAIL "$O/ram_c.log" "ram, control"
}
tape() {
	build tape pet_tape_tb de25/rtl/ddram_a5.sv rtl/tape.v "$T/pet_lib.sv" "$T/pet_tape_tb.sv"
	for d in 3 7 56; do "$O/tape/sim" +DIV=$d +GAP=5 > "$O/tape.log"; expect PASS "$O/tape.log" "tape, a step every $d clocks"; done
	plant de25/rtl/ddram_a5.sv "$O/ddram_bad.sv" 'if(wr_rq) begin' 'if(wr_rq && !DDRAM_BUSY) begin' 'else if(rd_rq) begin' 'else if(rd_rq && !DDRAM_BUSY) begin'
	build tape_c pet_tape_tb "$O/ddram_bad.sv" rtl/tape.v "$T/pet_lib.sv" "$T/pet_tape_tb.sv"
	"$O/tape_c/sim" +DIV=3 > "$O/tape_c.log"; expect FAIL "$O/tape_c.log" "tape, control"
}
side() {
	M="de25/rtl/pet_types_pkg.sv rtl/ieee_drive/ieee_misc.sv rtl/ieee_drive/ieeedrv_track.sv"
	build side pet_side_tb $M rtl/ieee_drive/ieeedrv_step.sv "$T/pet_lib.sv" "$T/pet_side_tb.sv"
	"$O/side/sim" > "$O/side.log"; expect PASS "$O/side.log" side
	plant rtl/ieee_drive/ieeedrv_step.sv "$O/step_bad.sv" '(hd_t ? SIDE1_START' '(hd ? SIDE1_START' '!mtr || side_new ||' '!mtr ||'
	build side_c pet_side_tb $M "$O/step_bad.sv" "$T/pet_lib.sv" "$T/pet_side_tb.sv"
	"$O/side_c/sim" > "$O/side_c.log"; expect FAIL "$O/side_c.log" "side, control"
}
# The real ROMs and upstream's empty images: run this one on your own machine. It builds once for one state of the sources
emu() {
	stamp=$(cat PET2001_DE25.qsf de25/files_de25.qip PET2001.sv rtl/*.* rtl/*/*.* rtl/*/roms/* roms/*.mif de25/rtl/* sys/*.* "$T"/pet_* | sha256sum)
	if [ "$stamp" != "$(cat "$O/emu.stamp" 2>/dev/null)" ]; then
		rm -f "$O/emu.stamp"; netlist
		python3 -I "$T/pet_prep.py" "$O" --fast
		git show HEAD:releases/Empty.d64 > "$O/d64"; git show HEAD:releases/Empty.d82 > "$O/d82"
		DEFS="$(tr '\n' ' ' < "$O/defs" | sed 's/-DMISTER_DE25=1//') -CFLAGS -O2"
		# the core and the shared video files; hps_io and the PLL are pet_lib.sv's
		F=$(grep "^$O/src/\|/sys/video_mixer\|/sys/video_freak\|/sys/video_freezer\|/sys/gamma_corr\|/sys/scandoubler\|/sys/hq2x" "$O/files")
		build emu pet_emu_tb $F "$ROOT/sys/math.sv" "$O/t65.v" "$T/pet_lib.sv" "$T/pet_emu_tb.sv"
		plant "$O/src/PET2001.sv" "$O/PET2001.sv" '.PAUSE_CTL(1)' '.PAUSE_CTL(0)'
		build emu_c pet_emu_tb $(echo "$F" | sed "s#$O/src/PET2001.sv#$O/PET2001.sv#") "$ROOT/sys/math.sv" "$O/t65.v" "$T/pet_lib.sv" "$T/pet_emu_tb.sv"
		DEFS=; echo "$stamp" > "$O/emu.stamp"
	fi
	for a in $1; do case $a in
		build) echo "emu: built" ;;
		4040) run_emu emu PASS "4040, serial link" +IMG=d64 +D4040 ;;
		8250) run_emu emu PASS "8250, serial link" +IMG=d82 ;;
		lane) run_emu emu PASS "8250, at the disk lane's speed" +IMG=d82 +BYTE=7 +LAT=6000 ;;
		# a host that takes 0.36 s to answer: the drive's self-test ends before the first track is there
		late) run_emu emu PASS "4040, a late host" +IMG=d64 +D4040 +BYTE=7 +LAT=20000000 ;;
		control) run_emu emu_c FAIL "8250, control" +IMG=d82 ;;
		*) echo "WRONG: no arm $a"; fail=1 ;;
	esac; done
}
run_emu() { # MODEL PASS|FAIL WHAT ARGS...
	m=$1 w=$2 t=$3; shift 3
	(cd "$O" && $m/sim "$@") > "$O/emu_$a.log"; grep '^  |\|^  step' "$O/emu_$a.log" || :; expect "$w" "$O/emu_$a.log" "emu, $t"
}
top() {
	need yosys; netlist
	python3 -I "$T/pet_prep.py" "$O" --elab
	ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
		-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
		sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
	# top.sh's own wrapper of the scaler's netlist
	sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
	[ -s "$O/wrap.py" ] || { echo "FAILED: pet_bench, top.sh has no wrapper text"; exit 1; }
	python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
	sed -n '/^module altera_syncram/,/^endmodule/p' "$T/pet_lib.sv" > "$O/syncram.sv"
	grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
	for s in judge emu faults; do python3 -I "$T/pet_elab.py" $s "$O" || fail=1; done
}
case "${1:-}" in
	top) top ;;
	ram|tape|side) need verilator; "$1" ;;
	emu) need verilator; emu "${2:-4040 8250 lane late control}" ;;
	all) need verilator; for a in ram tape side top; do "$a"; done; emu "4040 8250 lane late control" ;;
	*) sed -n '2,15p' "$0"; exit 2 ;;
esac
[ $fail = 0 ] && echo "PASSED: pet_bench $*" || { echo "FAILED: pet_bench $*"; exit 1; }
