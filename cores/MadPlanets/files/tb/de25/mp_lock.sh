#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# This board's whole core against upstream's, clock by clock (mp_lock_tb.sv), from the ROM download on.
#   TD=6 (default)  upstream's data arrive after its made clocks, the way the board's gates only work
#   TD=0            they arrive before them. It may end in FAIL: what differs is what upstream leaves to the routing (de25/NOTES.md)
# usage: tb/de25/mp_lock.sh [+plusargs]   env: DE25_TB_OUT, TD, MAP (qbert; reactor for +mod=7), SEED, FAULT (FILE|SED), MP_RUN (a name for the output), AGAIN=1 (runs what is built)
#        tb/de25/mp_lock.sh sound    the sound boards alone, longer (mp_snd_tb.sv), and the speech clock's table, all 256 values
#        tb/de25/mp_lock.sh faults [FROM TO]   every fault of the list below, planted alone, must be found
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = faults ]; then
	n=0; bad=0
	while IFS= read -r f; do
		n=$((n + 1)); [ $n -ge "${2:-1}" ] && [ $n -le "${3:-99}" ] || continue
		a='+frames=5'; case $f in *votrax*) a='sound +ms=60';; esac
		# shellcheck disable=SC2086
		if FAULT=$f MP_RUN=fault${2:-} SEED=1 sh tb/de25/mp_lock.sh $a > "${DE25_TB_OUT:-tb/out/de25}/mp_lock_fault${2:-}.log" 2>&1; then echo "MISSED $f"; bad=1
		elif grep -q '^FAIL: mp_\(lock, mod\|snd\)' "${DE25_TB_OUT:-tb/out/de25}/mp_lock_fault${2:-}.log"; then
			echo "found  $f: $(grep -m1 -o 'first difference: [^,]*, clock [0-9]*\|[1-9][0-9]* of [0-9]* bytes differ\|BAD.*\|[1-9][0-9]* of 256 values wrong' "${DE25_TB_OUT:-tb/out/de25}/mp_lock_fault${2:-}.log")"
		else echo "BROKEN $f"; tail -5 "${DE25_TB_OUT:-tb/out/de25}/mp_lock_fault${2:-}.log"; bad=1; fi
	done <<'LIST'
de25/rtl/mylstar_board_a5.v|/^x74298_a5 H12(/,/^);/s/ce(c5_r)/ce(CE_P)/
de25/rtl/mylstar_board_a5.v|s/(CPU_CLK & ~cpu_clk_d) ?/(~CPU_CLK \& cpu_clk_d) ?/
de25/rtl/mylstar_board_a5.v|s/^assign K13_8 = CLK5 | CLK;/assign K13_8 = CLK;/
de25/rtl/mem_a5.v|/^module cram_a5/,/^endmodule/s/if (en)/if (1'b1)/
de25/rtl/riot_a5.v|s/if (ce) begin/if (1'b1) begin/
de25/rtl/votrax_sound_a5.vhd|s/x"00/x"01/g
rtl/8088/biu_min.v|/WR_END  /s/8'h45/8'h43/
Arcade-QBert.sv|s/26'd715909/26'd715908/
LIST
	[ $bad = 0 ] && echo "PASSED: mp_lock faults ${2:-1} to ${3:-$n} of $n found" && exit 0
	echo "FAILED: mp_lock faults"; exit 1
fi
O=${DE25_TB_OUT:-tb/out/de25}/mp_lock/${MP_RUN:-run}; mkdir -p "$O/a" "$O/b"; O=$(cd "$O" && pwd)
if [ -z "${AGAIN:-}" ]; then
sh tb/de25/mp_vhdl.sh "$O/a"
UPSTREAM=1 sh tb/de25/mp_vhdl.sh "$O/b"
# upstream's netlist under other names
python3 -I - "$O/b/VotraxSound.v" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
for n in sorted(set(re.findall(r'^module (\w+)', t, re.M)), key=len, reverse=True): t = re.sub(r'\b%s\b' % n, 'up_' + n, t)
open(sys.argv[1], 'w').write(t)
PYEOF
python3 -I tb/de25/mp_ref.py "$O"
cp rtl/8088/microcode.mem "$O/"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
F=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
if [ -n "${FAULT:-}" ]; then
	f=${FAULT%%|*}; mkdir -p "$O/plant"; sed "${FAULT#*|}" "$f" > "$O/plant/$(basename "$f")"
	if cmp -s "$f" "$O/plant/$(basename "$f")"; then echo "FAIL mp_lock: the fault changes nothing"; exit 1; fi
	F=$(echo "$F" | sed "s@^de25/\(\.\./\)*$(echo "$f" | sed 's@^de25/@@')\$@$O/plant/$(basename "$f")@")
fi
W="-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-IMPLICIT -Wno-LATCH -Wno-UNOPTFLAT"
V="verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 +1364-2005ext+none --default-language 1800-2017 --timescale 1ns/1ps $W"
# upstream's text sees none of this board's macros
verilator -E -P -DMISTER_FB=1 -DTD="${TD:-6}" -DTK=6 -I"$O" --default-language 1800-2017 "$O/up.v" > "$O/up_e.v"
# shellcheck disable=SC2086
$V -DMISTER_DE25=1 -DMISTER_LW=1 -DMISTER_LW_PAD=1 -DMISTER_FB=1 -I"$O" -I. -Isys --top-module mp_lock_tb --Mdir "$O/obj" \
	tb/de25/mp_lock_tb.sv $F sys/de25/sync_fix.sv "$O/a/VotraxSound.v" "$O/up_e.v" "$O/b/VotraxSound.v" > "$O/build.log" 2>&1 < /dev/null ||
	{ grep -m 30 '%Error' "$O/build.log"; echo "FAIL mp_lock: does not build"; exit 1; }
fi
python3 -I tb/de25/mp_prog.py "$O" "${MAP:-qbert}" "${SEED:-1}"
if [ "${1:-}" = sound ]; then
	verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 --default-language 1800-2017 --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style \
		-Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-LATCH -Wno-UNOPTFLAT --top-module mp_snd_tb --Mdir "$O/obj_s" tb/de25/mp_snd_tb.sv de25/rtl/ma216_board_a5.v \
		de25/rtl/mem_a5.v de25/rtl/riot_a5.v de25/rtl/cpu6502_a5.v rtl/6502/ALU.v rtl/7400/x74138.v \
		"$O/a/VotraxSound.v" "$O/up_e.v" "$O/b/VotraxSound.v" > "$O/build_s.log" 2>&1 < /dev/null || { grep -m9 '%Error' "$O/build_s.log"; exit 1; }
	cd "$O"; shift; ./obj_s/Vmp_snd_tb "$@" 2>&1 < /dev/null | grep -v '^- ' | tee run.log; grep -q '^PASS' run.log; exit
fi
cd "$O"; echo "mp_lock: ${MAP:-qbert} map, seed ${SEED:-1}, TD ${TD:-6}, options: $*"
./obj/Vmp_lock_tb "+dir=$O" "$@" 2>&1 < /dev/null | grep -v '^- ' | tee run.log
grep -q '^PASS' run.log
