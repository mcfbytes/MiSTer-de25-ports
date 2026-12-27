#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The SDRAM controller of the DE25 build (RAM.sv, KFSDRAM.sv) on a strict model of this board's chip
# (pcxtega_sdram_tb.sv), at de25/core_mhz's phase and at the ends of the range de25/NOTES.md gives; two phases outside it
# must fail, and so must six planted faults, each with its own message. Then upstream's own two SDRAM benches on the DE25
# text. Needs Icarus Verilog.
# usage: tb/de25/pcxtega_sdram.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxtega_sdram; rm -rf "$O"; mkdir -p "$O"
command -v iverilog >/dev/null || { echo "pcxtega_sdram.sh: needs iverilog and vvp" >&2; exit 2; }
R="rtl/KFPC-XT/HDL/RAM.sv rtl/KFPC-XT/HDL/KFSDRAM/HDL/KFSDRAM.sv"
D="-DMISTER_DE25 -DENABLE_EMS=1 -DENABLE_UMB=1"
PS=$(sed -n 's/.*50@\([0-9]*\)ps.*/\1/p' de25/core_mhz); [ -n "$PS" ]
rc=0
run() { # PHASE WANT
	# shellcheck disable=SC2086
	iverilog -g2012 $D -Ppcxtega_sdram_tb.PS="$1" -s pcxtega_sdram_tb -o "$O/$1.vvp" tb/de25/pcxtega_sdram_tb.sv \
		tb/de25/pcxtega_sdram_model.sv $R > "$O/$1.log" 2>&1 || { echo "FAILED $1: does not build, $O/$1.log"; rc=1; return; }
	vvp "$O/$1.vvp" > "$O/$1.out" 2>&1 || true
	sed "s/^/  $1: /" "$O/$1.out" | tail -8
	if grep -q "tb: $2" "$O/$1.out"; then echo "ok   $1 ps"; else echo "FAILED $1 ps: no $2"; rc=1; fi
}
run "$PS" PASS
run 13500 PASS
run 18500 PASS
run 6000 FAIL
run 23000 FAIL
fault() { # NAME MESSAGE FILE SED
	c="$O/$(basename "$3")"; sed "$4" "$3" > "$c"
	if cmp -s "$3" "$c"; then echo "FAILED fault $1 did not apply"; rc=1; return; fi
	r=; for g in $R; do if [ "$g" = "$3" ]; then r="$r $c"; else r="$r $g"; fi; done
	# shellcheck disable=SC2086
	iverilog -g2012 $D -Ppcxtega_sdram_tb.PS="$PS" -Ppcxtega_sdram_tb.N=1500 -s pcxtega_sdram_tb -o "$O/f.vvp" \
		tb/de25/pcxtega_sdram_tb.sv tb/de25/pcxtega_sdram_model.sv $r > "$O/f.log" 2>&1 || { echo "FAILED fault $1: does not build"; tail -3 "$O/f.log"; rc=1; return; }
	vvp "$O/f.vvp" > "$O/f_$1.out" 2>&1 || true
	if [ "$1" = none ]; then grep -q "tb: PASS" "$O/f_$1.out" && echo "ok   the unchanged text passes the faults' short run" || { echo "FAILED the unchanged text, short run"; rc=1; }
	elif grep -q "tb: FAIL" "$O/f_$1.out" && grep -qE "$2" "$O/f_$1.out"; then echo "ok   fault caught: $1: $(grep -m1 -E "$2" "$O/f_$1.out" | cut -c1-140)"
	else echo "FAILED fault $1 not caught"; tail -5 "$O/f_$1.out"; rc=1; fi
	rm -f "$c"
}
S=rtl/KFPC-XT/HDL/KFSDRAM/HDL/KFSDRAM.sv; M=rtl/KFPC-XT/HDL/RAM.sv
fault none - $S '1s/^/ /'
fault two_startup_refreshes 'fewer than 8 refreshes' $S "s/16'd48 + sdram_trc/sdram_trc/"
fault short_trfc 'tRFC [1-9]' $S "s/sdram_trc  *= 16'd5-16'd1/sdram_trc = 16'd3-16'd1/"
fault rare_refresh 'refresh gap over' $S "s/sdram_force_refresh   = 16'd00400/sdram_force_refresh = 16'd01000/"
fault no_enable 'FAIL (byte|word) read' $S "s/state != WRITE/1'b1/"
fault early_answer 'FAIL (byte|word) read' $S "s/(state_counter > cas_latency)/(state_counter >= cas_latency)/"
fault masked 'FAIL (byte|word) read' $M "s/\\(sdram_ldqm  *= *\\)1'b0/\\11'b1/"
for t in ram_lookahead_tb ram_refresh_collision_tb; do
	# shellcheck disable=SC2086
	iverilog -g2012 $(iverilog -gno-strict-declaration -V >/dev/null 2>&1 && echo -gno-strict-declaration) $D -s $t -o "$O/$t.vvp" rtl/KFPC-XT/TESTBENCH/$t.sv $R > "$O/$t.log" 2>&1 && vvp "$O/$t.vvp" > "$O/$t.out" 2>&1 || true
	if grep -qE 'PASS|0 failed' "$O/$t.out" && ! grep -qE 'FAIL|TIMEOUT|[1-9][0-9]* failed' "$O/$t.out"; then echo "ok   $t"; else echo "FAILED $t: $O/$t.log, $O/$t.out"; rc=1; fi
done
[ $rc = 0 ] && echo "PASSED: pcxtega_sdram" || echo "FAILED: pcxtega_sdram"
exit $rc
