#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The console with its SDRAM (tb/de25/a78_console_tb.sv): 2600 on the TIA's and on MARIA's clock, 7800 with display DMA,
# Supercharger, 2600 with ARM calls; no word may differ from the DE10's controller, and refresh must keep its rate. Needs Verilator 5.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
command -v verilator >/dev/null || { echo "a78_console.sh: needs verilator" >&2; exit 2; }
# rtl/sdram.sv under another name, with a power-up state, as tb/de25/a78_sdram.sh makes it
sed -n "/^sed -e 's.^module sdram/,/sdram_ref.sv\"$/p" tb/de25/a78_sdram.sh > "$O/ref.sh"; O="$O" sh "$O/ref.sh"
python3 -I - > "$O/console_list.f" <<'PYEOF'
import re
for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+\[file join \S+ (\S+)', open('de25/files_de25.qip').read(), re.M):
    f = m.group(1)
    f = f[3:] if f.startswith('../') else 'de25/' + f
    if f != 'Atari7800.sv' and not f.startswith('sys/') and not f.endswith('/pll.sv'): print(f)
PYEOF
build() { # DIR CONTROLLER TOP
	sed -e "s|^de25/rtl/sdram_a5.sv|$2|" -e "s|^rtl/top.sv|$3|" "$O/console_list.f" > "$O/$1.f"
	verilator --binary --timing -j 1 -O3 --x-initial 0 --no-assert -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DMISTER_DE25 \
		-I. -Irtl --top-module tb -Mdir "$O/$1" -f "$O/$1.f" "$O/sdram_ref.sv" tb/de25/a78_console_tb.sv > "$O/$1.log" 2>&1 \
		|| { grep '%Error' "$O/$1.log" | head -20; tail -5 "$O/$1.log"; echo "FAILED: a78_console, no build"; exit 1; }
}
build a78_console de25/rtl/sdram_a5.sv rtl/top.sv
f=0
for a in "0 1 0" "0 0 0" "1 1 0" "2 1 0" "0 1 1" "0 0 1"; do
	set -- $a
	r=$("$O/a78_console/Vtb" +PROG=$1 +DRV=$2 +LN=$3 | grep -v finish); echo "$r"; echo "$r" | grep -q '^OK' || f=1
done
plant() { # NAME SED PROG
	sed "$2" rtl/top.sv > "$O/top_bad.sv"
	if cmp -s "$O/top_bad.sv" rtl/top.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	build a78_console_bad de25/rtl/sdram_a5.sv "$O/top_bad.sv"
	if "$O/a78_console_bad/Vtb" +PROG=$3 +DRV=1 | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "no slot in 2600 mode" 's/tia_en ? pclk0_q \&/tia_en ? 1'"'"'b0 \&/' 0
plant "the 2600 slot at phase 1" 's/pclk0_q <= pclk0;/pclk0_q <= pclk1;/' 0
[ $f = 0 ] && echo "PASSED: a78_console" || { echo "FAILED: a78_console"; exit 1; }
