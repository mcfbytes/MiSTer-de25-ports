#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# This board's whole emu, with the project's macros and the real hps_io, beside upstream's text (frontline_ref.py), on every edge of
# both clocks from the end of the download on (frontline_emu_tb.sv). The ROM set is our own (frontline_prog.py). The Z80 is a GHDL netlist
# of each side's VHDL.
# usage: tb/de25/frontline_emu.sh [+plusargs]       one run; without plusargs the list RUNS below
#        tb/de25/frontline_emu.sh faults [FROM TO]  every fault of the list, planted alone, must be found
# env: DE25_TB_OUT, RUN (a name for the output), AGAIN=1 (runs what is built), SEED, ROM (another set of 1E000 bytes), DLY (frontline_ref.py), FAULT (FILE|SED)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}
if [ "${1:-}" = faults ]; then
	n=0; bad=0; r=fault${2:-}
	while IFS= read -r f; do
		n=$((n + 1)); [ $n -ge "${2:-1}" ] && [ $n -le "${3:-99}" ] || continue
		if FAULT=$f RUN=$r sh tb/de25/frontline_emu.sh +frames=4 > "$T/$r.log" 2>&1; then echo "MISSED $f"; bad=1
		elif grep -q '^FAIL: frontline_emu, [1-9]' "$T/$r.log"; then echo "found  $f: $(grep -m1 -o '^first difference: [^,]*, clock [0-9]*' "$T/$r.log")"
		else echo "BROKEN $f"; tail -5 "$T/$r.log"; bad=1; fi
	done <<'LIST'
rtl/TaitoSJCore.v|s/if (HN0_FALL) begin/if (ce6 \& ~syncbus_HN[0]) begin/
rtl/TaitoSJCore.v|s/if (ce6) MA <= next_ma/if (ceb6) MA <= next_ma/
rtl/TaitoSJCore.v|s/= U68B ? RGB_r : 9'd0;/= RGB_r;/
rtl/TaitoSJCore.v|s/if (!PRY)   PRIORITY/if (!SMD3)  PRIORITY/
rtl/TaitoSJCore.v|s/else if (RD_END \& !EXRHR)/else if (RD_END)/
rtl/TaitoSJ_sync_bus.v|s/HPIX_nx\[8\] ? 1'b1 : /1'b0 ? 1'b1 : /
rtl/TaitoSJ_hit_bus.v|s/ | ({8{HLP_EN_NX\[1\]}} \& HD_nx)//
rtl/TaitoSJ_objbus.v|s/else if (ceb6) QX_bus/else if (ce6) QX_bus/
rtl/TaitoSJ_game_sound.v|s/ \& WR5000, DATA5000_r/, DATA5000_r/
rtl/TaitoSJ_game_sound.v|s/ce1p5 \& ~int_freq \& (int_counter == 16'd0)/ce1p5 \& (int_counter == 16'd1)/
de25/rtl/T80pa_a5.vhd|s/w := '1';/w := '0';/
de25/rtl/mem_a5.v|s/if (we_c) vmem\[addr_c\]/if (we_c \&\& addr_c != 0) vmem[addr_c]/
rtl/jtframe_fir.v|s/hist\[pt_wr\] <= /hist[pt_rd] <= /
rtl/ttl_chips.v|s/always @(posedge clk) if (ce) begin/always @(posedge clk) if (ce | ~PE) begin/
LIST
	[ $bad = 0 ] && echo "PASSED: frontline_emu faults ${2:-1} to ${3:-$n} of $n found" && exit 0
	echo "FAILED: frontline_emu faults"; exit 1
fi
if [ $# = 0 ]; then
	fail=0; n=0
	while IFS='|' read -r name args; do
		n=$((n + 1))
		# shellcheck disable=SC2086
		if AGAIN=$([ $n = 1 ] || echo 1) sh tb/de25/frontline_emu.sh $args > "$T/frontline_emu_$n.log" 2>&1; then echo "ok   $name: $(grep '^PASS' "$T/frontline_emu_$n.log")"
		else echo "FAIL $name"; tail -30 "$T/frontline_emu_$n.log"; fail=1; fi
	done <<'RUNS'
with the 68705, keys, sticks, autofire, pause, a reset from the menu|+play +frames=3 +st=1000000000
no 68705, game byte 3 (turned the other way, Alpine's answers), HQ2x|+mod=3 +frames=5 +st=8
Vertical in the menu, CRT 75 %, no pause with the menu, small deadzone|+mod=4 +frames=5 +st=406000024
RUNS
	if AGAIN=1 sh tb/de25/frontline_emu.sh +play +nopad +frames=1 > "$T/frontline_emu_c.log" 2>&1 || ! grep -q '^FAIL each pad' "$T/frontline_emu_c.log"; then echo "FAIL control: no pad sent is not seen"; fail=1
	else echo "ok   control: no pad sent is seen"; fi
	[ $fail = 0 ] && echo "PASSED: frontline_emu, $n runs" || { echo "FAILED: frontline_emu"; exit 1; }
	exit 0
fi
O=$T/frontline_emu/${RUN:-run}; mkdir -p "$O/a" "$O/b"; O=$(cd "$O" && pwd)
if [ -z "${AGAIN:-}" ]; then
F=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
VH=
if [ -n "${FAULT:-}" ]; then
	f=${FAULT%%|*}; mkdir -p "$O/plant"; p=$O/plant/$(basename "$f"); sed "${FAULT#*|}" "$f" > "$p"
	if cmp -s "$f" "$p"; then echo "FAIL frontline_emu: the fault changes nothing"; exit 1; fi
	case $f in *.vhd) VH=$p;; *) F=$(echo "$F" | sed "s@^de25/\(\.\./\)*$(echo "$f" | sed 's@^de25/@@')\$@$p@"); echo "$F" | grep -q "^$p\$" || { echo "FAIL frontline_emu: $f is not in the list"; exit 1; };; esac
fi
A5FILE=$VH sh tb/de25/frontline_vhdl.sh "$O/a"
UPSTREAM=1 sh tb/de25/frontline_vhdl.sh "$O/b"
python3 -I tb/de25/frontline_ref.py "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
cp rtl/firjt49.hex "$O/"
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' FrontLine_DE25.qsf)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' FrontLine_DE25.qsf)
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/de25/sync_fix.sv"
W="-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-IMPLICIT -Wno-LATCH -Wno-UNOPTFLAT -Wno-PROCASSWIRE -Wno-TIMESCALEMOD"
# upstream's text sees none of this board's macros
verilator -E -P -DMISTER_FB=1 -DRUN48=frontline_emu_tb.dut.run48 -DRUN32=frontline_emu_tb.dut.run32 -I"$O" --default-language 1800-2017 "$O/up.v" > "$O/up_e.v"
# shellcheck disable=SC2086
verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 --timescale 1ns/1ps $W -CFLAGS "-O2" $D -DGAP="$GAP" -I"$O" -I. -Isys -Isys/de25 \
	--top-module frontline_emu_tb --Mdir "$O/obj" -o sim tb/de25/frontline_emu_tb.sv $F $LINK "$O/a/T80pa_a5.v" "$O/up_e.v" "$O/b/T80pa.v" > "$O/build.log" 2>&1 < /dev/null ||
	{ grep -A3 '%Error' "$O/build.log" | head -60; echo "FAIL frontline_emu: does not build"; exit 1; }
fi
[ -n "${ROM:-}" ] || { ROM=$O/rom.bin; python3 -I tb/de25/frontline_prog.py "$ROM" "${SEED:-1}"; }
cd "$O"; echo "frontline_emu: seed ${SEED:-1}, options: $*"
./obj/sim "+rom=$ROM" "$@" 2>&1 < /dev/null | grep -v '^- ' | tee run.log
grep -q '^PASS' run.log
