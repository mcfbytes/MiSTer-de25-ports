#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The port's clock rewrite against upstream's text, compared at every rising edge of CLKSYS (tb/de25/fm7_lock_tb.sv). Upstream's
# simulator gives a register on a derived clock the values after CLKSYS's edge; the port takes them half a clock later.
# usage: tb/de25/fm7_lock.sh [quick|full|pix|faults [MS]|run MS MACHINE [SAME]|tree [MS]]   (default quick)
#   quick   the pixel path, the beeper, and 150 ms of each machine from its reset, on programs of our own (fm7_lock_rom.py)
#   full    the same with 1 s of each machine for each of SEEDS (default "1 2 3 4"); even seeds play the tape at normal speed
#   faults  every planted fault of fm7_lock.py (or FAULTS="names") must be caught
#   run     one run; SAME=MB60H010,t77_decode takes those modules from the port on both sides (de25/NOTES.md, "The compare")
#   tree    the ROMs of rtl/roms: BASIC, typing, a tape
# env: DE25_TB_OUT, DE25_TB_IMAGE (default r513-vl:local), BASE (edf37e2, or a directory with that text), JOBS (4), SEED (run: 1),
#      KEEP=1 (fm7_lock_rom.py's keep), DISK (a .d77 for "run", from outside the repository)
# Verilator 5, without --threads: upstream measured that threads change the result.
set -eu
cd "$(dirname "$0")/../.."
if ! command -v verilator >/dev/null 2>&1; then
	exec docker run --rm --memory 8g -u "$(id -u):$(id -g)" -e HOME=/tmp -e BASE -e DE25_TB_OUT -e GIT_CONFIG_COUNT=1 \
		-e GIT_CONFIG_KEY_0=safe.directory -e GIT_CONFIG_VALUE_0='*' -v "$PWD:$PWD" -w "$PWD" "${DE25_TB_IMAGE:-r513-vl:local}" \
		sh tb/de25/fm7_lock.sh "$@"
fi
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/fm7_lock.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "$O"' EXIT
build() { # NAME TOP [fm7_lock.py's options]
	n=$1; top=$2; shift 2; mkdir -p "$O/$n"
	python3 -I -B tb/de25/fm7_lock.py "$O/$n" "${BASE:-edf37e2}" "$@" > "$O/$n/py.log" || { cat "$O/$n/py.log"; return 1; }
	cat > "$O/$n/ram.sv" <<'SV'
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
// a write's own read is not defined on the board: give something that is neither the old nor the new word
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? ~data_a : mem[address_a]; end
endmodule
SV
	cat > "$O/$n/main.cpp" <<CPP
#include "V$top.h"
#include "verilated.h"
int main(int argc, char** argv) {
	VerilatedContext c; c.commandArgs(argc, argv);
	V$top t{&c};
	while (!c.gotFinish()) { t.clk = 1; t.eval(); c.timeInc(1); t.clk = 0; t.eval(); c.timeInc(1); }
	t.final();
}
CPP
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN -Wno-style --no-timing --converge-limit 6000 \
		--timescale-override 1ps/1ps --Mdir "$O/$n/obj" --top-module "$top" -Irtl -Itb/de25 -CFLAGS -O2 rtl/clocks.svh "$O/$n/ram.sv" \
		de25/rtl/ram_a5.sv de25/rtl/fm7_ram_a5.sv de25/rtl/wd1793_dpram_a5.sv de25/rtl/de25_ev.sv "$O/$n/a.sv" "$O/$n/b.sv" \
		tb/de25/fm7_lock_tb.sv "$O/$n/main.cpp" > "$O/$n/build.log" 2>&1 \
		|| { echo "FAIL $n does not build"; grep -m12 '%Error' "$O/$n/build.log"; return 1; }
}
# the core names ./roms/x and ./audio/x: a directory for each seed's ROMs of our own, or one with the repository's
world() { # SEED|tree
	d=$O/w$1; [ -d "$d" ] && return
	mkdir -p "$d"; ln -s "$PWD/audio" "$d/audio"
	if [ "$1" = tree ]; then ln -s "$PWD/rtl/roms" "$d/roms"
	else python3 -I -B tb/de25/fm7_lock_rom.py "$d/roms" "$1" ${KEEP:+keep}; ln -s "$PWD/rtl/roms/kanji.rom.mem" "$d/roms/kanji.rom.mem"; fi
}
go() { # NAME TOP LOG plusargs (SEED: the ROMs)
	n=$1; top=$2; log=$O/$n/$3.log; shift 3
	d=$O/w$SEED; [ "$SEED" = tree ] || set -- "$@" +OWN=1 "+DISK=$d/roms/disk.d77"
	( cd "$d" && "$O/$n/obj/V$top" "$@" ) > "$log" 2>&1 || :
	{ echo "$n, ROMs $SEED: $*" | sed "s# +DISK.*##"; grep 'DIFF\|^SEEN\|^FAIL\|^PASS\|%Warning.*readmem' "$log" | head -26; } > "$log.sum"
	cat "$log.sum"
	grep -q '^PASS' "$log" && ! grep -q 'DIFF\|^FAIL' "$log"
}
arms() { # MODEL; arms from stdin, "SEED plusargs", JOBS at a time; true if all pass
	k=0; : > "$O/bad"
	while read -r SEED args; do
		world "$SEED"; k=$((k + 1))
		# shellcheck disable=SC2086
		{ go "$1" fm7_lock_tb "arm$k" $args || echo "arm $k" >> "$O/bad"; } </dev/null &
		[ $((k % ${JOBS:-4})) != 0 ] || wait
	done
	wait; [ $k != 0 ] && [ ! -s "$O/bad" ]
}
own() { # MS SEEDS
	for s in $2; do for k in 0 1 2; do echo "$s +MS=$1 +MACHINE=$k +NORMAL=$(((s + 1) % 2))"; done; done
}
fail=0
case ${1:-quick} in
	quick|full|pix)
		SEED=1; world 1
		build pix fm7_pix_tb && go pix fm7_pix_tb run || fail=1
		[ "${1:-quick}" = pix ] || { build beep fm7_beep_tb && go beep fm7_beep_tb run || fail=1
			if go beep fm7_beep_tb race +RACE=1; then echo "FAIL the race of the beeper was not seen"; fail=1; else echo "ok   strobes on the timer's edge differ, as they must"; fi; }
		if [ "${1:-quick}" != pix ]; then
			build m fm7_lock_tb || exit 1
			if [ "$1" = full ]; then own 1000 "${SEEDS:-1 2 3 4}"; else own 150 1; fi > "$O/arms"
			arms m < "$O/arms" || fail=1
		fi;;
	tree)	# the repository's ROMs: to the prompt with typing, RUN"" on a tape at 3x and at normal speed, and a rewind
		build m fm7_lock_tb || exit 1
		printf 'tree %s\n' "+MS=${2:-4500} +MACHINE=0" "+MS=${2:-4500} +MACHINE=0 +NORMAL=1" "+MS=${2:-6500} +MACHINE=1" "+MS=${2:-3000} +MACHINE=2" > "$O/arms"
		arms m < "$O/arms" || fail=1;;
	run)
		build m fm7_lock_tb same="${4:-}" || exit 1
		SEED=${SEED:-1}; world "$SEED"
		go m fm7_lock_tb run ${DISK:+"+DISK=$DISK"} +MS="${2:-300}" +MACHINE="${3:-0}" || fail=1;;
	faults)
		SEED=1; world 1
		fault() { # NAME
			f=$1
			case $f in
				no_load_event|no_clear|palette_unheld|pixel_on_fall) top=fm7_pix_tb; a=;;
				ram_write_lost) top=fm7_lock_tb; a="+MS=${2:-150} +MACHINE=0";;    # the FM-7's own main RAM strobe
				*) top=fm7_lock_tb; a="+MS=${2:-150} +MACHINE=1";;
			esac
			build "$f" $top fault="$f" || { echo "FAIL fault $f"; return; }
			# shellcheck disable=SC2086
			if go "$f" $top run $a > /dev/null; then echo "FAIL fault $f: not caught"
			elif grep -q 'DIFF' "$O/$f/run.log"; then echo "ok   fault $f: $(grep -m1 'DIFF' "$O/$f/run.log")"
			else echo "FAIL fault $f: no difference printed"; tail -3 "$O/$f/run.log"; fi
			rm -rf "${O:?}/$f"
		}
		k=0
		for f in ${FAULTS:-$(sed -n "s/^    '\([a-z_]*\)': ('rtl.*/\1/p" tb/de25/fm7_lock.py)}; do
			k=$((k + 1)); fault "$f" > "$O/f$k.out" 2>&1 &
			[ $((k % ${JOBS:-4})) != 0 ] || wait
		done
		wait; cat "$O"/f*.out; grep -q '^ok' "$O/f1.out" || fail=1
		! grep -q '^FAIL' "$O"/f*.out && [ "$(cat "$O"/f*.out | grep -c '^ok')" = $k ] || fail=1;;
	*) echo "usage: fm7_lock.sh [quick|full|pix|tree [MS]|faults [MS]|run MS MACHINE [SAME]]" >&2; exit 2;;
esac
[ $fail = 0 ] && echo "PASSED: fm7_lock ${1:-quick}" || { echo "FAILED: fm7_lock ${1:-quick}"; exit 1; }
