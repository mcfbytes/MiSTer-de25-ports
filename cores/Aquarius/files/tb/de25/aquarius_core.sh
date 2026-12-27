#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Aquarius.sv as the DE25 build reads it, from reset to BASIC, the tape player and a cartridge (aquarius_core_tb.sv), with the
# project's macros and files, the VHDL as GHDL netlists and a stand-in for hps_io. Registers and RAM start at 0. Then twice
# with a planted fault that builds without an error on Quartus: an undeclared vd_addr, and the tape's state at 0 on every clock.
# usage: tb/de25/aquarius_core.sh [good|bad_top|bad_tape ...]   (default: all three; needs GHDL and Verilator 5)
# env: DE25_TB_OUT (default tb/out/de25)
set -eu
ARMS=${*:-good bad_top bad_tape}
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/aquarius_core
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/aquarius_vhdl.sh "$O"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
def plant(src, dst, a, b):
    t = open(src, encoding='latin1', newline='').read()
    if t.count(a) != 1: sys.exit('aquarius_core: FAIL the planted fault finds no place in ' + src)
    open(O + '/' + dst, 'w', encoding='latin1', newline='').write(t.replace(a, b))
plant('Aquarius.sv', 'bad_top.sv', '\t.video_addr(vd_addr),', '\t.video_addr(),')
plant('rtl/tape.v', 'bad_tape.v', 'case(state)', "case(3'd0)")
f = re.findall(r'X"([0-9A-F]{2})"', open('rtl/char_rom.vhd', encoding='latin1').read())
if len(f) != 2048: sys.exit('aquarius_core: FAIL %d bytes in char_rom.vhd' % len(f))
open(O + '/char.hex', 'w').write('\n'.join(f) + '\n')
PYEOF
# a5_tdp alone: ram_a5.sv's other modules need Altera's altera_syncram
sed -n '/^module a5_tdp /,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/a5_tdp.sv"
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)"$/-D\1/p' Aquarius_DE25.qsf)
run() { # NAME TOP TAPE
	# shellcheck disable=SC2086
	verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK $D -I"$O" -I. -Isys --top-module tb \
		--Mdir "$O/$1" -o sim tb/de25/aquarius_core_tb.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv \
		sys/scandoubler.v sys/hq2x.sv sys/math.sv tb/de25/de25_stubs.sv de25/rtl/pll.sv "$O/a5_tdp.sv" de25/rtl/gen_dpram_a5.sv \
		"$3" rtl/video.v rtl/pad.v rtl/ym2149.sv "$O/core.v" "$2" > "$O/$1.build.log" 2>&1 || { tail -20 "$O/$1.build.log"; echo "aquarius_core: FAIL $1 does not build"; exit 1; }
	(cd "$O" && "./$1/sim") > "$O/$1.log" 2>&1 || true
	echo "$1: $(grep -c '^ok' "$O/$1.log" || true) ok, $(grep -c '^FAIL' "$O/$1.log" || true) FAIL"
}
bad=0
for a in $ARMS; do
	case $a in
	good) run good Aquarius.sv rtl/tape.v; grep -E '^(ok|FAIL|DONE)' "$O/good.log" || true
		grep -q '^DONE' "$O/good.log" && ! grep -q '^FAIL' "$O/good.log" || bad=1 ;;
	bad_top) run bad_top "$O/bad_top.sv" rtl/tape.v; grep '^FAIL the picture' "$O/bad_top.log" || bad=1 ;;
	bad_tape) run bad_tape Aquarius.sv "$O/bad_tape.v"; grep '^FAIL tape' "$O/bad_tape.log" || bad=1 ;;
	*) echo "aquarius_core: FAIL no arm $a"; exit 2 ;;
	esac
done
if [ $bad = 0 ]; then echo "aquarius_core: PASS ($ARMS)"; else echo "aquarius_core: FAIL"; exit 1; fi
