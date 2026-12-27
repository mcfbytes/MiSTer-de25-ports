#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict chip model on the console's bus schedule, at de25/core_mhz's phase; planted faults
# that must fail; and a table of phases against round trips. Needs iverilog 12, or DE25_TB_IMAGE.

# usage: tb/de25/sv_sdram.sh [--quick|--faults|--table]   (default: the full run, then the faults)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "sv_sdram.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/sv_sdram.sh "$@"
fi
P=$(sed -n 's/^64 16 64@\([0-9]*\)ps$/\1/p' de25/core_mhz)
[ -n "$P" ] || { echo "sv_sdram.sh: de25/core_mhz is not '64 16 64@<phase>ps'" >&2; exit 1; }
mk() { rm -f "$1"; iverilog -g2012 -s tb -o "$1" tb/de25/sv_sdram_tb.sv tb/de25/sv_sdram_chip.sv "$2"; }
mk "$O/sv_sdram.vvp" de25/rtl/sdram_a5.sv
run() { vvp -n "$@"; }
if [ "${1:-}" = --table ]; then
	f=0
	for rt in 0 3000 4000 5000 5500 6500 8000; do
		l="round trip $rt ps:"
		for p in 6500 7812 8500 9500 10500 11500 12500 13500 14500; do
			if run "$O/sv_sdram.vvp" +P=$p +TCO=$((rt*3/5)) +TPD=$((rt*2/5)) +DIV=20 | grep -q '^OK'; then l="$l $p"; else l="$l -"; fi
		done; echo "$l"
		# core_mhz's phase must hold for every round trip the board can have (de25/NOTES.md); 0 is there to show the window's edge
		case $rt in
		0) case "$l" in *" $P"*) echo "FAIL no round trip fails at $P ps: the model has no lower edge"; f=1;; esac;;
		*) case "$l" in *" $P"*) ;; *) echo "FAIL $P ps at a round trip of $rt ps"; f=1;; esac;;
		esac
	done
	if [ $f = 0 ]; then echo "PASSED: sv_sdram --table"; exit 0; else echo "FAILED: sv_sdram --table"; exit 1; fi
fi
f=0
judge() { # NAME VVP ARGS: a fault counts only if the bench ran to its end and said BAD
	n=$1; shift; r=$(run "$@") || true
	if echo "$r" | grep -q '^BAD$'; then echo "ok   fault caught: $n: $(echo "$r" | grep '^T=' | sed 's/^[^:]*: //')"
	else echo "FAIL fault '$n' not caught"; echo "$r" | tail -3; f=1; fi
}
D=1; [ "${1:-}" = "" ] || D=10          # the faults run at DIV=10, so the design must pass there too
r=$(run "$O/sv_sdram.vvp" +P="$P" +DIV=$D); echo "$r"; echo "$r" | grep -q '^OK' || f=1
if [ "${1:-}" = "" ]; then r=$(run "$O/sv_sdram.vvp" +P="$P" +DIV=10); echo "$r"; echo "$r" | grep -q '^OK' || f=1; fi
if [ "${1:-}" = --quick ]; then if [ $f = 0 ]; then echo "PASSED: sv_sdram --quick"; exit 0; else echo "FAILED: sv_sdram --quick"; exit 1; fi; fi
judge "refresh slot one clk_sys late" "$O/sv_sdram.vvp" +P="$P" +DIV=10 +SLOT=1
plant() { # NAME SED: the edited controller must differ and must fail
	sed "$2" de25/rtl/sdram_a5.sv > "$O/sv_sdram_bad.sv"
	if cmp -s "$O/sv_sdram_bad.sv" de25/rtl/sdram_a5.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	mk "$O/sv_sdram_bad.vvp" "$O/sv_sdram_bad.sv"
	judge "$1" "$O/sv_sdram_bad.vvp" +P="$P" +DIV=10
}
plant "tRCD of 1 clock" "s/STATE_CONT  = 3'd3/STATE_CONT  = 3'd2/"
plant "no start-up refresh" 's/mode <= MODE_REF/mode <= MODE_RESET/'
plant "start-up wait of 20 us" "s/INIT_WAIT = 14'd12800/INIT_WAIT = 14'd1280/"
plant "refresh outside the slot" 's/(ref_slot & ~old_slot)/1'"'"'b1/'
plant "no refresh slot" 's/(ref_slot & ~old_slot)/1'"'"'b0/'
plant "read data taken a clock early" "s/STATE_READY = 3'd6/STATE_READY = 3'd5/"
plant "the byte a clock later" 's/fresh ? dq_in : last_data/last_data/'
if [ $f = 0 ]; then echo "PASSED: sv_sdram"; else echo "FAILED: sv_sdram"; exit 1; fi
