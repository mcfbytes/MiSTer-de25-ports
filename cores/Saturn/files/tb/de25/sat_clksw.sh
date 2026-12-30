#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_clksw.sh [scratch dir]: the Saturn core's four-rate clock switch (de25/rtl/pll.sv, sat_clkmux4.sv) on IOPLL models:
# no short pulse, clk_sys in phase with clk_ram, clk_sys still while the memories are quiet; then three planted faults.
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
W=${1:-$here/tb/de25/work/sat_clksw}; mkdir -p "$W"
IV=${IVERILOG:-iverilog}; VP=${VVP:-vvp}
run() { # NAME PLL MUX
	"$IV" -g2012 -s sat_clksw_tb -o "$W/$1.vvp" "$2" "$3" "$here/tb/de25/sat_pll_models.sv" "$here/tb/de25/sat_clksw_tb.sv"
	"$VP" -n "$W/$1.vvp" > "$W/$1.log" 2>&1 || :
}
P=$here/de25/rtl/pll.sv M=$here/de25/rtl/sat_clkmux4.sv
run good "$P" "$M"; tail -1 "$W/good.log"
grep -q '^PASS' "$W/good.log" || { head -20 "$W/good.log"; exit 1; }
fault() { # NAME FILE(P|M) SED
	local p=$P m=$M
	if [ "$2" = P ]; then sed "$3" "$P" > "$W/$1.sv"; cmp -s "$P" "$W/$1.sv" && { echo "FAIL $1 changed nothing"; exit 1; }; p=$W/$1.sv
	else sed "$3" "$M" > "$W/$1.sv"; cmp -s "$M" "$W/$1.sv" && { echo "FAIL $1 changed nothing"; exit 1; }; m=$W/$1.sv; fi
	run "$1" "$p" "$m"
	if grep -q '^PASS' "$W/$1.log"; then echo "FAIL planted fault $1 not seen"; exit 1; fi
	echo "PASS planted fault $1 seen: $(grep -m1 FAIL "$W/$1.log")"
}
fault posedge_off  M 's/always @(negedge inclk\[i\]) e2/always @(posedge inclk[i]) e2/'
fault no_drain     P 's/if (&cnt \&\& s_park\[1\])/if (\&cnt)/'
fault swapped_rate P 's/{p352_ram, p320_ram, n352_ram,  n320_ram}/{p320_ram, p352_ram, n352_ram,  n320_ram}/'
