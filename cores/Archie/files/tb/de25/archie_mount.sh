#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A disk in drive 0 and 1 as Main announces it (0x1D the size, 0x1C the drive), through hps_io into rtl/fdc, and a sector read
# (tb/de25/archie_mount_tb.sv), for the DE25's text and the DE10's. Without either message the read must fail and ask for nothing.
# Then the write protection of each drive by itself; the DE10's text, upstream's one bit for both, must fail there.
# usage: tb/de25/archie_mount.sh   (needs Verilator 5)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "archie_mount.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/archie_mount; rm -rf "$O"; mkdir -p "$O"; bad=0
for t in de25 de10; do
	W=$(python3 -I - rtl/archimedes_top.v $t <<'P'
import re,sys
s=open(sys.argv[1],encoding='latin-1').read(); m=re.findall(r'`ifdef MISTER_DE25\s+\.img_wp\s*\(\s*(.*?)\s*\)\s*,.*\n`else\s+\.img_wp\s*\(\s*(.*?)\s*\)\s*,',s); assert len(m)==1; print(m[0][sys.argv[2]=='de10'])
P
	)
	D="-DMISTER_DE25=1 -DMISTER_LW=1 -DMISTER_LW_PAD=1 de25/rtl/fdc1772_dpram_a5.sv de25/rtl/ram_a5.sv"; [ $t = de25 ] || D=
	# shellcheck disable=SC2086
	verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PROCASSWIRE -Isys --top-module tb \
		--Mdir "$O/$t" tb/de25/archie_mount_tb.sv sys/hps_io.sv rtl/fdc/fdc1772.sv rtl/fdc/floppy.v "-DIMG_WP=$W" $D > "$O/$t.log" 2>&1 || { grep -A3 %Error "$O/$t.log" | head -20; echo "FAILED: archie_mount, $t does not build"; exit 1; }
	for s in 3 1 2 0; do
		"$O/$t/Vtb" +SEND=$s > "$O/$t.$s" 2>&1 || :; w=FAIL; [ $s = 3 ] && w=PASS
		if grep -q "^$w" "$O/$t.$s" && { [ $s = 3 ] || [ "$(grep -c 'status .*, 0 blocks' "$O/$t.$s")" = 2 ]; }; then r=ok; else r=FAIL; bad=1; fi
		echo "$r   $t, messages $s (1 size, 2 mount): $(grep '^drive' "$O/$t.$s" | tr '\n' ';')"
	done
	"$O/$t/Vtb" +WP > "$O/$t.wp" 2>&1 || :; w=PASS; [ $t = de10 ] && w=FAIL
	if grep -q "^$w" "$O/$t.wp" && { [ $t = de25 ] || { grep -q '^BENCH drive 1' "$O/$t.wp" && grep -q '^BENCH drive 0' "$O/$t.wp"; }; }; then echo "ok   $t, write protection: $w as expected, $(grep -c '^BENCH' "$O/$t.wp" || :) wrong"; else echo "FAIL $t, write protection"; grep '^BENCH' "$O/$t.wp" | head -4; bad=1; fi
done
[ $bad = 0 ] && echo "PASSED: archie_mount" || { echo "FAILED: archie_mount"; exit 1; }
