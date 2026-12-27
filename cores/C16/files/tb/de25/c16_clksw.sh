#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The change of TV standard on a running machine (tb/de25/c16_clksw_tb.sv) at several phases between the two PLLs, and
# planted faults that must fail. Needs iverilog 12, or DE25_TB_IMAGE. Status: de25/NOTES.md, "Checks".
# usage: tb/de25/c16_clksw.sh   env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE; CHANGES, BYTES, STARTS for a short run
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "c16_clksw.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/c16_clksw.sh
fi
one() { # PLL DDRAM START SEED
	iverilog -g2012 -DMISTER_DE25=1 -s tb -P tb.NTSC_START="$3" -P tb.SEED="$4" -P tb.CHANGES="${CHANGES:-40}" -P tb.BYTES="${BYTES:-4000}" -o "$O/c16_clksw.vvp" tb/de25/c16_clksw_tb.sv "$1" "$2" &&
		vvp -n "$O/c16_clksw.vvp" | grep -v finish
}
f=0
k=0; for st in ${STARTS:-0 1234 8730 17000 30000}; do k=$((k + 1)); r=$(one de25/rtl/pll.sv de25/rtl/ddram_a5.sv $st $((k * 5)) || :); echo "$r"; echo "$r" | grep -q '^OK' || f=1; done
caught() { # NAME WHAT PLL DDRAM: BAD with this WHAT, on a run that is OK without the fault
	r=$(one "$3" "$4" 1234 10 || :)
	if echo "$r" | grep -qE "$2" && echo "$r" | grep -q '^BAD'; then echo "ok   fault caught: $1: $(echo "$r" | grep -oE "$2" | head -1)"; else echo "FAIL fault '$1' not caught: $r"; f=1; fi
}
sed 's/ST_DRAIN: if (s_park\[1\] & s_idle\[1\]) begin/ST_DRAIN: begin/' de25/rtl/pll.sv > "$O/pll_bad.sv"
if cmp -s "$O/pll_bad.sv" de25/rtl/pll.sv; then echo "FAIL the fault in pll.sv did not apply"; f=1; fi
caught "the tape reader is not waited for" "owed [1-9][0-9]*" "$O/pll_bad.sv" de25/rtl/ddram_a5.sv
# upstream's DDR client, which looks at a request and at the data only while the port is not busy: bytes are lost, or the tape stops
sed 's/output        ready  .*/output ready, output [63:0] dout64/' rtl/ddram.sv > "$O/ddram_up.sv"
caught "upstream's ddram.sv" "(holes|wrong) [1-9][0-9]*|no end, sent [1-9][0-9]*, played [0-9]*" de25/rtl/pll.sv "$O/ddram_up.sv"
[ $f = 0 ] && echo "PASSED: c16_clksw" || { echo "FAILED: c16_clksw"; exit 1; }
