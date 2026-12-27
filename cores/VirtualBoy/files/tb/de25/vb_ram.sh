#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/cache_ram_a5.sv against the DE10's rtl/Mem/cache_ram.v on Intel's altsyncram model (vb_ram_tb.sv), in the
# shapes the core uses, and the luma tables' .hex against their .mif. Then each planted fault must fail.
# usage: ALTERA_MF=<quartus>/eda/sim_lib/altera_mf.v tb/de25/vb_ram.sh
# needs iverilog 12 and Intel's file, which is not in the repository; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
[ -f "${ALTERA_MF:-}" ] || { echo "vb_ram.sh: set ALTERA_MF to Intel's altera_mf.v" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/vb_ram; mkdir -p "$O"
sed -e 's/^module cache_ram$/module cache_ram_de10/' -e 's/^module cache_ram_dp$/module cache_ram_dp_de10/' rtl/Mem/cache_ram.v > "$O/de10.v"
[ "$(grep -c '^module cache_ram.*_de10$' "$O/de10.v")" = 2 ] || { echo "FAIL vb_ram: the DE10 text's modules were not found"; exit 1; }
L=vip_luma_temporal_sdr22_hlg700_e1023   # Intel's model writes a file beside the .mif, so it gets copies
cp rtl/VIP/${L}_even.mif "$O/even.mif"; cp rtl/VIP/${L}_odd.mif "$O/odd.mif"
run() {   # NAME DUT AW DW
	iverilog -g2012 -DALTERA_RESERVED_QIS -Pvb_ram_tb.AW="$3" -Pvb_ram_tb.DW="$4" \
		-Pvb_ram_tb.EVEN="\"$O/even.mif\"" -Pvb_ram_tb.ODD="\"$O/odd.mif\"" \
		-Pvb_ram_tb.EVEN_HEX="\"rtl/VIP/${L}_even.hex\"" -Pvb_ram_tb.ODD_HEX="\"rtl/VIP/${L}_odd.hex\"" \
		-s vb_ram_tb -o "$O/$1.vvp" tb/de25/vb_ram_tb.sv "$2" "$O/de10.v" "$ALTERA_MF" > "$O/$1.err" 2>&1 ||
		{ head -20 "$O/$1.err"; echo "FAIL vb_ram: $1 does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
for a in "vip 16 8" "wram 15 8" "frame 12 40" "line 10 24" "history 7 18" "strip 7 16"; do
	# shellcheck disable=SC2086
	set -- $a
	run "$1" de25/rtl/cache_ram_a5.sv "$2" "$3"
	# a memory without a table: Intel's model complains about the file " " and starts at zero
	grep -v -e 'finish called' -e 'Invalid input file name  \.' -e 'argument (vpiReg)' "$O/$1.log" | tail -6 | cut -c1-240
	grep -q '^PASS' "$O/$1.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" de25/rtl/cache_ram_a5.sv > "$O/$1.sv"
	cmp -s de25/rtl/cache_ram_a5.sv "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" 7 16
	if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1 ($2) fails: $(sed -n 's/^FAIL: //p' "$O/$1.log" | cut -c1-34)"
	else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
fault old1 "one port: a write reads the old word"  's/assign q_o = .*/assign q_o = raw_q;/'
fault olda "port A: a write reads the old word"    's/assign q_a_o = .*/assign q_a_o = raw_a_q;/'
fault oldb "port B: a write reads the old word"    's/assign q_b_o = .*/assign q_b_o = raw_b_q;/'
fault nowb "port B does not write"                 's/if (wren_b_i) mem_q/if (1'"'"'b0) mem_q/'
fault hold "a read waits for no write"             's/^\t\traw_q   <= /\t\tif (!wrote_q) raw_q <= /'
fault init "the tables are not loaded"             's/initial \$readmemh.*/initial mem_q[0] = 0;/'
[ $fail = 0 ] && echo "PASSED: vb_ram" || { echo "FAILED: vb_ram"; exit 1; }
