#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core of this board (emu, the core's VHDL as GHDL reads it, the real hps_io) beside upstream's, on made-up ROMs.
# de25_top above it is not in this simulation. Upstream's side: its Arcade-Defender.sv and VHDL under up_ names, its
# rtl/dpram.vhd by defender_dpram_ref.vhd. usage: tb/de25/defender_emu.sh [faults]   (GHDL, Verilator 5 on PATH)
# env: DE25_TB_OUT, AGAIN=1 (runs what is built), BASE (master), FAULT (FILE|SED), RUNS (the list of plusarg sets, `;` between them)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = faults ]; then
	n=0; bad=0; L=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$L"
	while IFS= read -r f; do
		n=$((n + 1)); [ $n -ge "${2:-1}" ] && [ $n -le "${3:-99}" ] || continue
		if FAULT=$f RUNS="+mod=1 +st=40000 +frames=3" sh tb/de25/defender_emu.sh > "$L/defender_emu_fault.log" 2>&1; then echo "MISSED $f"; bad=1
		elif grep -q '^FAIL: defender_emu mod' "$L/defender_emu_fault.log"; then echo "found  $f"
		else echo "BROKEN $f"; tail -5 "$L/defender_emu_fault.log"; bad=1; fi
	done <<'LIST'
de25/rtl/defender_ram_a5.vhd|s/tail <= tail + 1;/null;/
de25/rtl/defender_ram_a5.vhd|s/waddr <= addr_b when we_b = '1' else queue_a/waddr <= queue_a/
de25/rtl/defender_a5.vhd|s/raddr => video_scan_addr,/raddr => cpu_to_video_addr,/
de25/rtl/williams_sound_board_a5.vhd|s/cpu_hold <= not ce_089;/cpu_hold <= '0';/
Arcade-Defender.sv|s/^assign core_flip = is_vertical_game & status\[18\];/assign core_flip = 1'b0;/
LIST
	[ $bad = 0 ] && echo "PASSED: defender_emu faults ${2:-1} to ${3:-$n} of $n found" && exit 0
	echo "FAILED: defender_emu faults"; exit 1
fi
BASE=${BASE:-master}
O=${DE25_TB_OUT:-tb/out/de25}/defender_emu; [ -n "${AGAIN:-}" ] || rm -rf "$O"; mkdir -p "$O/a" "$O/b" "$O/plant"; O=$(cd "$O" && pwd)
if [ -z "${AGAIN:-}" ]; then
# a fault is planted in a copy of the tree's de25 and top files
T=$PWD
if [ -n "${FAULT:-}" ]; then
	T=$O/plant; cp -r de25 tb files.qip rtl sys Arcade-Defender.sv "$T/"
	f=${FAULT%%|*}; sed "${FAULT#*|}" "$f" > "$T/$f"
	if cmp -s "$f" "$T/$f"; then echo "FAIL defender_emu: the fault changes nothing"; exit 1; fi
fi
sh "$T/tb/de25/defender_vhdl.sh" "$O/a"
UPSTREAM=1 sh tb/de25/defender_vhdl.sh "$O/b"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# upstream's netlist and emu under other names, without this board's macros
python3 -I - "$O/b/defender.v" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
for n in sorted(set(re.findall(r'^module (\w+)', t, re.M)), key=len, reverse=True): t = re.sub(r'\b%s\b(?=\s*(\(|#|\w+\s*\(|$))' % n, 'up_' + n, t, flags=re.M) if n != 'defender' else re.sub(r'^module defender\b', 'module up_defender', t, flags=re.M)
open(sys.argv[1], 'w').write(t)
PYEOF
git show "$BASE:Arcade-Defender.sv" > "$O/up_top.sv"
verilator -E -P -DMISTER_FB=1 -DMISTER_LW=1 -DMISTER_LW_PAD=1 -I"$O" -I. -Isys --default-language 1800-2017 "$O/up_top.sv" > "$O/up_e.sv"
sed -i -e 's/^module emu\b/module up_emu/' -e 's/^defender defender$/up_defender defender/' "$O/up_e.sv"
grep -q '^module up_emu' "$O/up_e.sv" && grep -q '^up_defender defender' "$O/up_e.sv" || { echo "FAIL defender_emu: upstream's names not renamed"; exit 1; }
F=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' Defender_DE25.qsf)
( cd "$T"
# shellcheck disable=SC2086
verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 +1364-2005ext+none --default-language 1800-2017 --timescale 1ns/1ps \
	-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-IMPLICIT -Wno-UNOPTFLAT $D -I"$O" -I. -Isys --top-module defender_emu_tb \
	--Mdir "$O/obj" tb/de25/defender_emu_tb.sv tb/de25/defender_pll.sv $F sys/hps_io.sv sys/lw_cdc.sv \
	$(ls sys/ocram_*.sv sys/hps_ocram_*.sv sys/lw_*.sv | grep -v lw_cdc) sys/de25/*disk*.sv sys/de25/sync_fix.sv \
	"$O/up_e.sv" "$O/a/defender.v" "$O/b/defender.v" > "$O/build.log" 2>&1 < /dev/null ) ||
	{ grep -m 30 '%Error' "$O/build.log"; echo "FAIL defender_emu: does not build"; exit 1; }
fi
python3 -I tb/de25/defender_prog.py "$O" 1
cd "$O"; bad=0
# Defender, Colony 7 flipped and turned with HQ2x, Mayday, Jin turned
IFS=';'
for a in ${RUNS:-+mod=0 +st=0;+mod=1 +st=40008;+mod=2 +st=0;+mod=3 +st=8000000}; do
	unset IFS
	# shellcheck disable=SC2086
	./obj/Vdefender_emu_tb $a < /dev/null 2>&1 | grep --line-buffered -v '^- ' | tee run.log
	grep -q '^PASS' run.log || bad=1
	IFS=';'
done
[ $bad = 0 ] && echo "PASSED: defender_emu" || { echo "FAILED: defender_emu"; exit 1; }
