#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core of this board (emu, the core's VHDL as GHDL reads it, the real hps_io) beside upstream's, on made-up ROMs.
# de25_top above it is not in this simulation. Upstream's side: its Arcade-Robotron.sv and VHDL under up_ names, its
# rtl/dpram.vhd by robotron_dpram_ref.vhd. usage: tb/de25/robotron_emu.sh [faults]   (GHDL, Verilator 5 on PATH)
# env: DE25_TB_OUT, AGAIN=1 (runs what is built), BASE (master), FAULT (FILE|SED), RUNS (the list of plusarg sets, `;` between them)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = faults ]; then
	n=0; bad=0; L=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$L"
	while IFS= read -r f; do
		n=$((n + 1)); [ $n -ge "${2:-1}" ] && [ $n -le "${3:-99}" ] || continue
		if FAULT=$f RUNS="+mod=0 +st=0 +frames=3" sh tb/de25/robotron_emu.sh > "$L/robotron_emu_fault.log" 2>&1; then echo "MISSED $f"; bad=1
		elif grep -q '^FAIL: robotron_emu mod' "$L/robotron_emu_fault.log"; then echo "found  $f"
		else echo "BROKEN $f"; tail -5 "$L/robotron_emu_fault.log"; bad=1; fi
	done <<'LIST'
de25/rtl/robotron_ram_a5.vhd|s/tail <= tail + 1;/null;/
de25/rtl/williams_rom_a5.vhd|s/=> low_we,/=> high_we,/
de25/rtl/williams_soc_a5.vhd|s/cpu_halt_in_n <= cpu_halt_n and (not dl_upload) and (not pause);/cpu_halt_in_n <= cpu_halt_n and (not dl_upload);/
de25/rtl/sc1_a5.vhd|s/xorval <= x"04"/xorval <= x"00"/
de25/rtl/williams_sound_board_a5.vhd|s/cpu_hold <= not ce_089;/cpu_hold <= '0';/
LIST
	[ $bad = 0 ] && echo "PASSED: robotron_emu faults ${2:-1} to ${3:-$n} of $n found" && exit 0
	echo "FAILED: robotron_emu faults"; exit 1
fi
BASE=${BASE:-master}
O=${DE25_TB_OUT:-tb/out/de25}/robotron_emu; [ -n "${AGAIN:-}" ] || rm -rf "$O"; mkdir -p "$O/a" "$O/b" "$O/plant"; O=$(cd "$O" && pwd)
if [ -z "${AGAIN:-}" ]; then
# a fault is planted in a copy of the tree's de25 and top files
T=$PWD
if [ -n "${FAULT:-}" ]; then
	T=$O/plant; cp -r de25 tb files.qip rtl sys Arcade-Robotron.sv "$T/"
	f=${FAULT%%|*}; sed "${FAULT#*|}" "$f" > "$T/$f"
	if cmp -s "$f" "$T/$f"; then echo "FAIL robotron_emu: the fault changes nothing"; exit 1; fi
fi
sh "$T/tb/de25/robotron_vhdl.sh" "$O/a"
UPSTREAM=1 sh tb/de25/robotron_vhdl.sh "$O/b"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# upstream's netlist, emu and CPU under other names, without this board's macros
python3 -I - "$O/b/robotron.v" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
for n in sorted(set(re.findall(r'^module (\w+)', t, re.M)) | {'mc6809is'}, key=len, reverse=True):
    t = re.sub(r'^module %s\b' % n, 'module up_' + n, t, flags=re.M)
    t = re.sub(r'^(\s+)%s(?=\s+\w+\s*\()' % n, r'\1up_' + n, t, flags=re.M)
# upstream's component spells the CPU's DOut as Dout and leaves the matching to Quartus; Verilator matches by case
t, k = re.subn(r'(up_mc6809is\s+\w+\s*\([^;]*?\.)Dout\(', r'\1DOut(', t)
if k != 1: sys.exit('FAIL robotron_emu: the CPU instance')
open(sys.argv[1], 'w').write(t)
PYEOF
git show "$BASE:Arcade-Robotron.sv" > "$O/up_top.sv"
verilator -E -P -DMISTER_FB=1 -I"$O" -I. -Isys --default-language 1800-2017 "$O/up_top.sv" > "$O/up_e.sv"
# the port list is written out upstream: its HPS_BUS gets this board's width
sed -i -e 's/^module emu\b/module up_emu/' -e 's/\[45:0\]\([ \t]*HPS_BUS\)/[383:0]\1/' \
	-e 's/^williams_soc soc\b/up_williams_soc soc/' -e 's/^williams_rom cpu_prog_rom\b/up_williams_rom cpu_prog_rom/' \
	-e 's/^williams_ram ram\b/up_williams_ram ram/' -e 's/^williams_audio audio_output\b/up_williams_audio audio_output/' "$O/up_e.sv"
[ "$(grep -c '^up_williams_\|^module up_emu\|\[383:0\]' "$O/up_e.sv")" = 6 ] || { echo "FAIL robotron_emu: upstream's names not renamed"; exit 1; }
# Upstream's CPU. Its NMI latch has no start value and its made clock never falls here (the board ties NMI off), so
# Quartus 17 with ALLOW_POWER_UP_DONT_CARE must hold it at 1; a simulator needs that written.
git show "$BASE:rtl/mc6809is.v" > "$O/up6809.v"
verilator -E -P --default-language 1800-2017 "$O/up6809.v" > "$O/up_cpu.v"
sed -i -e 's/^module mc6809is\b/module up_mc6809is/' -e 's/^reg     NMILatched;/reg     NMILatched = 1;/' "$O/up_cpu.v"
grep -q '^module up_mc6809is' "$O/up_cpu.v" && grep -q 'NMILatched = 1;' "$O/up_cpu.v" || { echo "FAIL robotron_emu: upstream's CPU not prepared"; exit 1; }
F=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' Robotron_DE25.qsf)
( cd "$T"
# shellcheck disable=SC2086
verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 +1364-2005ext+none --default-language 1800-2017 --timescale 1ns/1ps \
	-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-IMPLICIT -Wno-UNOPTFLAT $D -I"$O" -I. -Isys --top-module robotron_emu_tb \
	--Mdir "$O/obj" tb/de25/robotron_emu_tb.sv tb/de25/robotron_pll.sv $F sys/hps_io.sv sys/lw_cdc.sv \
	$(ls sys/ocram_*.sv sys/hps_ocram_*.sv sys/lw_*.sv | grep -v lw_cdc) sys/de25/*disk*.sv sys/de25/sync_fix.sv \
	"$O/up_e.sv" "$O/up_cpu.v" "$O/a/robotron.v" "$O/b/robotron.v" > "$O/build.log" 2>&1 < /dev/null ) ||
	{ grep -m 30 '%Error' "$O/build.log"; echo "FAIL robotron_emu: does not build"; exit 1; }
fi
python3 -I tb/de25/robotron_prog.py "$O" 1
cd "$O"; bad=0
# Robotron (0), Splat! (2, the second blitter), Stargate (4), Sinistar (6, turned, HQ2x, speech), Playball (7, turned), Blaster (9, stereo)
IFS=';'
for a in ${RUNS:-+mod=0 +st=0;+mod=2 +st=40;+mod=4 +st=0;+mod=6 +st=8;+mod=7 +st=8000000;+mod=9 +st=0}; do
	unset IFS
	# shellcheck disable=SC2086
	./obj/Vrobotron_emu_tb $a < /dev/null 2>&1 | grep --line-buffered -v '^- ' | tee run.log
	grep -q '^PASS' run.log || bad=1
	IFS=';'
done
[ $bad = 0 ] && echo "PASSED: robotron_emu" || { echo "FAILED: robotron_emu"; exit 1; }
