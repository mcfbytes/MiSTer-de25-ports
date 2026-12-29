#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/gamate_sdram.sv against a strict chip model at the phase of de25/core_up, a phase and round-trip table, and
# planted faults that must fail. Needs iverilog 12, or DE25_TB_IMAGE (a container image that has it).
# usage: tb/de25/gamate_sdram.sh [--table]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "gamate_sdram.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/gamate_sdram.sh "$@"
fi
PH=$(sed -n 's/.*@\([0-9]*\)ps$/\1/p' de25/core_up)
mk() { rm -f "$1"; iverilog -g2012 -s tb -o "$1" tb/de25/gamate_sdram_tb.sv tb/de25/gamate_sdram_chip.sv "$2" 2>&1 | grep -v "explicit lifetime" || :; }
mk "$O/gamate_sdram.vvp" de25/rtl/gamate_sdram.sv
[ -s "$O/gamate_sdram.vvp" ] || { echo "FAILED: gamate_sdram, the bench does not compile"; exit 1; }
run() { vvp -n "$@" | grep -v '^  chip\|finish'; }
if [ "${1:-}" = --table ]; then
	for rt in 0 2000 4000 5000 6500 8000; do
		l="round trip $rt ps:"
		for P in 1000 2000 3000 5000 7000 8000 9500 11000 12500 14000 15000 16000 18000 20000 24000; do
			if run "$O/gamate_sdram.vvp" +P=$P +TCO=$((rt*3/5)) +TPD=$((rt*2/5)) +DIV=20 | grep -q '^OK'; then l="$l $P"; else l="$l -"; fi
		done; echo "$l"
	done; exit 0
fi
f=0
r=$(run "$O/gamate_sdram.vvp" +P="$PH"); echo "$r"; echo "$r" | grep -q '^OK' || f=1
plant() { # NAME SED: the edited controller must differ and must fail
	sed "$2" de25/rtl/gamate_sdram.sv > "$O/gamate_bad.sv"
	if cmp -s "$O/gamate_bad.sv" de25/rtl/gamate_sdram.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	mk "$O/gamate_bad.vvp" "$O/gamate_bad.sv"
	[ -s "$O/gamate_bad.vvp" ] || { echo "FAIL fault '$1' does not compile"; f=1; return; }
	# caught only by the bench's own verdict: a run that ends without one proves nothing
	case $(run "$O/gamate_bad.vvp" +P="$PH" +DIV=4 | grep -E '^(OK|BAD)$' || :) in
	BAD) echo "ok   fault caught: $1" ;;
	OK) echo "FAIL fault '$1' not caught"; f=1 ;;
	*) echo "FAIL fault '$1': no verdict"; f=1 ;;
	esac
}
plant "upstream's schedule, data taken 3 clocks after the READ" "s/STATE_CONT  = 3'd3/STATE_CONT  = 3'd2/"
plant "one more clock in the slot" "s/STATE_LAST  = 3'd6/STATE_LAST  = 3'd7/"
plant "no start-up refresh" 's/mode <= MODE_REF/mode <= MODE_RESET/'
plant "start-up wait of 20 us" "s/INIT_WAIT = 13'd7100/INIT_WAIT = 13'd710/"
plant "no forced refresh" "s/ref_age == REF_EVERY/1'b0/"
plant "a refresh at any idle clock" 's/ref_due \&\& \&rd_low/ref_due/'
plant "no refresh while a download stalls" "s/ref_due \&\& \&rd_low/1'b0/"
plant "a write that comes during a refresh is lost" 's/if(ch0_wr & ~old_wr) begin/if(ch0_wr \& ~old_wr \& state == STATE_IDLE) begin/'
[ $f = 0 ] && echo "PASSED: gamate_sdram" || { echo "FAILED: gamate_sdram"; exit 1; }
