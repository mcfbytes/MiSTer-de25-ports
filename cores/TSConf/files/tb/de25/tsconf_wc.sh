#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core with the real ROMs and a real card image, up to Wild Commander, once with a quick host and once with a slow link: the
# commands on the card's bus must be the same ones. About 3 minutes for a second of the machine's time, on 2 cores.
# usage: tb/de25/tsconf_wc.sh ROMDIR IMAGE [MS [BYTE_US]]   ROMDIR has boot0.rom and boot1.rom; MS 2500, BYTE_US 2.8 a byte
# env: SD_CARD, the sd_card.sv to use (sys/sd_card.sv); UPSTREAM=1 builds upstream's text; DE25_TB_OUT; DE25_TB_BASEDIR as in
#      tsconf_lock.sh. The pictures stay in OUT/tsconf_wc. ROMs and images do not belong in the repository. Needs verilator 5, GHDL
set -eu
cd "$(dirname "$0")/../.."
R=$(cd "${1:?usage: tb/de25/tsconf_wc.sh ROMDIR IMAGE [MS [BYTE_US]]}" && pwd); I=$(realpath "${2:?no image}"); MS=${3:-2500}; BT=${4:-2.8}
O=${DE25_TB_OUT:-tb/out/de25}/tsconf_wc; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
UP=${DE25_TB_BASEDIR:-$O/base}
[ -n "${DE25_TB_BASEDIR:-}" ] || { mkdir -p "$UP"; git archive a625a30 TSConf.sv rtl | tar -x -C "$UP"; }
sh tb/de25/tsconf_vhdl.sh "$O"
python3 -B -I tb/de25/tsconf_lock.py "$O" "$UP"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
ln -s "$PWD/de25" "$O/de25"
# TR-DOS's page is upstream's file, not tsconf_lock.py's program
python3 -I - "$UP/rtl/z80/trdos504T_3DXX.mif" "$O/dxx.hex" <<'EOF'
import re, sys
m = [None] * 256
for a, d in re.findall(r'(?m)^\s*([0-9A-Fa-f]+)\s*:\s*([^;]*);', open(sys.argv[1]).read()):
    for i, x in enumerate(d.split()): m[int(a, 16) + i] = int(x, 16)
assert None not in m
open(sys.argv[2], 'w').write(''.join('%02x\n' % x for x in m))
EOF
awk '/^`ifdef MISTER_DE25/ {p = 1} /^module tsconf_lock_tb/ {exit} p' tb/de25/tsconf_lock_tb.sv > "$O/wc_models.sv"
L=de25.f D=-DMISTER_DE25=1; [ -z "${UPSTREAM:-}" ] || { L=up.f; D=; }
[ -z "${SD_CARD:-}" ] || sed -i "s#^.*/*sd_card\.sv\$#$(realpath "$SD_CARD")#" "$O/$L"
# shellcheck disable=SC2046,SC2086
verilator --cc --exe --build --no-assert -j 2 -O3 --x-assign 0 --x-initial 0 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style --prefix Vtb \
	--top-module tsconf_lock_tb -Mdir "$O/b" $D -I"$O" -I. -Irtl -Isys -Irtl/sound/jt12 -Irtl/sound/opl3 tb/de25/tsconf_wc_tb.sv \
	"$O/hps_io.sv" $(cat "$O/$L") "$O/core.v" "$PWD/tb/de25/tsconf_wc.cpp" > "$O/build.log" 2>&1 ||
	{ grep -A4 '%Error\|error:' "$O/build.log" | head -40; echo "FAILED: tsconf_wc did not build"; exit 1; }
cd "$O"
./b/Vtb "$R/boot0.rom" "$R/boot1.rom" "$I" "$O/quick" "$MS" 40 0.12 > quick.log & a=$!
./b/Vtb "$R/boot0.rom" "$R/boot1.rom" "$I" "$O/slow" "$MS" 100 "$BT" > slow.log & b=$!
wait $a; wait $b
for x in quick slow; do echo "$x: $(tail -n 1 $x.log), $(grep -c '^CMD18' $x.log) reads"; grep '^CMD' $x.log | awk '{print $1, $2}' | sed '$d' > $x.cmd; done
n=$(wc -l < slow.cmd); [ "$(wc -l < quick.cmd)" -ge "$n" ] || n=$(wc -l < quick.cmd)
head -n "$n" quick.cmd > q; head -n "$n" slow.cmd > s
if [ "$n" -gt 200 ] && cmp -s q s; then echo "PASSED: tsconf_wc, $MS ms, $BT us a byte: $n commands the same"
else echo "the first that differ:"; diff q s | head -6; echo "FAILED: tsconf_wc, $MS ms, $BT us a byte"; exit 1; fi
