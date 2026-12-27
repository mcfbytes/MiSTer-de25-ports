#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# emu with real clocks (mlc_emu_tb.sv): the ROM download through hps_io at the project's GAP into the strict SDRAM model, and the
# change of monitor through de25/rtl/pll_video.sv. Then planted faults, each of which must be named.
# The Egret's ROM is not needed: any bytes do. usage: sh tb/de25/mlc_emu.sh [F]   env: DE25_TB_OUT; needs GHDL, Verilator 5
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mlc_emu; mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/mlc_vhdl.sh "$O"
{ echo '`begin_keywords "1364-2005"'
  perl -pe 's/\\(\w+)\.(\w+)(?=\s)/$1__$2/g; s/^module TG68KdotC_Kernel\b/module TG68KdotC_Kernel_nl/i' "$O/mlcvhdl.v"
  echo '`end_keywords'; } > "$O/vhdl_nl.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path[:0] = [os.path.abspath('de25/tools'), os.path.abspath('tb/de25')]
import mlc_boxes, qfiles
O = sys.argv[1]
e = qfiles.parse('MacLC_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
hdl = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/MacLC.sv', 'w').write(mlc_boxes.no_pragma(open('MacLC.sv').read()))
open(O + '/files', 'w').write('\n'.join(O + '/MacLC.sv' if f == 'MacLC.sv' else f for f in hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + x.value for x in e if x.kind == 'VERILOG_MACRO') + '\n')
open(O + '/boxes.sv', 'w').write(mlc_boxes.boxes())
PYEOF
run() { # name [file sed-expression]
	n=$1; L=$(cat "$O/files")
	if [ $# -gt 1 ]; then
		mkdir -p "$O/$n.src"; sed "$3" "$2" > "$O/$n.src/${2##*/}"
		! cmp -s "$2" "$O/$n.src/${2##*/}" || { echo "BENCH: the fault changes nothing" > "$O/$n.log"; return 0; }
		L=$(echo "$L" | sed "s#^$2\$#$O/$n.src/${2##*/}#")
	fi
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD --timescale 1ns/1ps --x-initial 0 $(cat "$O/defs") -I"$O" -I. \
		-Irtl -Irtl/egret -Isys/de25 -Isys --Mdir "$O/$n" --top-module tb tb/de25/mlc_emu_tb.sv tb/de25/st_sdram_model.sv "$O/boxes.sv" $L \
		sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/de25/de25_sdram_clk.sv sys/video_freak.sv sys/math.sv "$O/vhdl_nl.v" > "$O/$n.build" 2>&1 ||
		{ { echo "BENCH: not built"; grep -m8 -A3 '%Error' "$O/$n.build"; } > "$O/$n.log"; return 0; }
	"$O/$n/Vtb" > "$O/$n.log" 2>&1 || true
}
run base
grep -v '^- ' "$O/base.log" | tail -30
grep -q '^PASS$' "$O/base.log" || { echo "mlc_emu: FAIL"; exit 1; }
[ "${1:-}" = F ] || { echo "mlc_emu: PASS"; exit 0; }
run no_wait  "$O/MacLC.sv"           's/^			ioctl_wait <= 1;/			ioctl_wait <= 0;/' &
run no_quiet "$O/MacLC.sv"           's/^			pix_quiet   <= 1.b1;/			pix_quiet   <= 1'"'b0"';/' &
run no_reset "$O/MacLC.sv"           's/^		vidrst_meta <= ~n_reset || ~pll_video_locked || pix_quiet;/		vidrst_meta <= ~pll_video_locked;/' &
run same_pll de25/rtl/pll_video.sv 's/\.inclk1x(clk_rgb)/.inclk1x(clk_vga)/' &
wait
rc=0
for x in 'no_wait:^BAD ROM word' 'no_quiet:^BAD: no quiet time' 'no_reset:[1-9][0-9]* changes of rate while' 'same_pll:^BAD picture 512x384'; do
	n=${x%%:*}; if r=$(grep -m1 -E "${x#*:}" "$O/$n.log") && ! grep -q BENCH "$O/$n.log"; then echo "ok   $n: $r"; else echo "FAIL $n: not named"; tail -4 "$O/$n.log"; rc=1; fi
done
[ $rc = 0 ] && echo "mlc_emu F: PASS, 4 faults named" || { echo "mlc_emu F: FAIL"; exit 1; }
