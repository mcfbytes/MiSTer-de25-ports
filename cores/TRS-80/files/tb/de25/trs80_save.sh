#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Savestates through the whole machine (trs80_save_tb.sv): a made-up state is loaded from slot 0 and saved to slot 1 at once,
# on a memory port with random waits, some of them 5 us long. Screen and memory must come back word for word.
#   wait    the DE25 text: must pass
#   nowait  the save engine does not wait for the port, as upstream's text: must fail
# usage: tb/de25/trs80_save.sh   (needs GHDL 4 and Verilator 5)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "trs80_save: DID NOT RUN, needs verilator"; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/trs80_save
rm -rf "$O" && mkdir -p "$O"; O=$(cd "$O" && pwd)
sed -E "s/^(\t+when x\"(0b|34)\" => if) \(ss_dd_ready = '1'\)/\1 (true)/" de25/rtl/trs80_a5.vhd > "$O/trs80_a5.vhd"
[ "$(grep -c 'if (true) then' "$O/trs80_a5.vhd")" = 2 ] || { echo "trs80_save: FAIL, nowait plants nothing"; exit 1; }
sh tb/de25/trs80_ghdl.sh netlist "$O/wait.v"
sh tb/de25/trs80_ghdl.sh netlist "$O/nowait.v" "$O/trs80_a5.vhd"
fail=0
for n in wait nowait; do
	verilator --binary --timing -j 1 -O3 --x-initial 0 --x-assign 0 -DMISTER_DE25 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		-Wno-BLKANDNBLK --top-module tb --Mdir "$O/$n" tb/de25/trs80_save_tb.sv tb/de25/trs80_stubs.sv de25/rtl/ram_a5.sv \
		de25/rtl/dpram_a5.sv rtl/keyboard.sv rtl/ym2149.sv rtl/z80_regset.sv rtl/ddram.sv rtl/fdc1771/floppy.v rtl/fdc1771/fdc1771.sv \
		"$O/$n.v" > "$O/$n.log" 2>&1 || { grep -m20 '%Error' "$O/$n.log"; echo "trs80_save: FAIL, $n does not build"; exit 1; }
	"$O/$n/Vtb" > "$O/$n.log" 2>&1 || true
	echo "$n: $(grep -m1 "^FAIL" "$O/$n.log" || :) $(grep "^END" "$O/$n.log" || echo "did not end")"
done
grep -q '^END .* 0 errors$' "$O/wait.log" || { grep -m5 '^FAIL' "$O/wait.log" || :; fail=1; }
grep -q '^END .* [1-9][0-9]* errors$' "$O/nowait.log" || { echo "FAIL the planted fault was not seen"; fail=1; }
[ $fail = 0 ] && echo "trs80_save: PASS" || { echo "trs80_save: FAIL"; exit 1; }
