#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs the whole console twice in step, on the DE25's SDRAM controller and on a perfect memory with the DE10's timing
# (ws_core_tb.sv), with upstream's three test programs from testroms/, and once more with 32 KB of cartridge RAM for the
# savestates to move; then with the perfect memory's word one clk_ram after the fast-forward deadline, where the two
# must differ. usage: tb/de25/ws_core.sh [MS [HOLD]]   ms in each mode and ms a key is held (default 8 1, about 10 minutes; 100 20: an hour)
# needs Verilator 5, GHDL; env: DE25_TB_OUT (default tb/out/de25); WS_CORE_STEP=build or run: only that half
set -eu
cd "$(dirname "$0")/../.."
MS=${1:-8} HOLD=${2:-1}
O=${DE25_TB_OUT:-tb/out/de25}/ws_core
mkdir -p "$O"; O=$(cd "$O" && pwd)
if [ "${WS_CORE_STEP:-build}" = build ]; then
sh tb/de25/ws_vhdl.sh "$O"
# a5_tdp alone: the rest of ram_a5.sv instantiates altera_syncram
sed -n '/^module a5_tdp/,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/a5_tdp.sv"
verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-TIMESCALEMOD --x-assign 0 --x-initial fast -CFLAGS "-O2 -march=native" \
	-DMISTER_DE25 --Mdir "$O/vl" --top-module ws_core_tb -o core -j 1 tb/de25/ws_core_tb.sv tb/de25/ws_sdram_model.sv \
	rtl/sdram.sv "$O/a5_tdp.sv" "$O/swantop.v" > "$O/build.log" 2>&1 ||
	{ grep -m20 'Error\|error' "$O/build.log"; echo "ws_core: FAIL (build)"; exit 1; }
echo "ws_core: built"
[ -z "${WS_CORE_STEP:-}" ] || exit 0
fi
fail=0
for t in timingtest windowtest spritepriority timingtest+ram; do
	r=${t%+ram}; ram=0; [ $t = $r ] || ram=2
	w=$(python3 -I -c 'import sys
d = open(sys.argv[1], "rb").read()
open(sys.argv[2], "w").write("".join("%02x%02x\n" % (d[i + 1], d[i]) for i in range(0, len(d), 2)))
print(len(d) // 2)' "testroms/$r/$r.ws" "$O/$r.hex")
	"$O/vl/core" +rom="$O/$r.hex" +words="$w" +ms="$MS" +hold="$HOLD" +ram=$ram > "$O/$t.log" 2>&1 || true
	echo "== $t"; grep -v '^- ' "$O/$t.log" || true
	grep -q '^PASS ws_core' "$O/$t.log" || fail=1
done
"$O/vl/core" +rom="$O/timingtest.hex" +words=32768 +ms="$MS" +hold="$HOLD" +lat=13 > "$O/fault.log" 2>&1 || true
if grep -q '^FAIL ws_core' "$O/fault.log" && grep -q 'clocks that differ [1-9]' "$O/fault.log"; then echo "fault, a late word: caught"; else echo "fault, a late word: MISSED"; fail=1; fi
[ $fail = 0 ] && echo "ws_core: PASS" || { echo "ws_core: FAIL"; exit 1; }
