# SPDX-License-Identifier: GPL-3.0-or-later
# Sourced by the apple1_*.sh benches, from the repository root: builds one arm of a bench with Verilator 5 and runs it.
# Every register starts at 0, as on both boards. "vtb ARM DIR TOP DEFINES FILES..." leaves DIR/ARM.log.
command -v verilator >/dev/null || { echo "$(basename "$0"): needs verilator 5" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/$(basename "$0" .sh); rm -rf "$O"; mkdir -p "$O"
fail=0
bad() { echo "FAIL $(basename "$0" .sh): $*"; fail=1; }
vtb() {
	arm=$1; dir=$2; top=$3; defs=$4; shift 4
	# shellcheck disable=SC2086
	verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style $defs \
		--Mdir "$dir/$arm.obj" --top-module "$top" -o tb "$@" > "$dir/$arm.build" 2>&1 ||
		{ bad "$arm does not build"; grep -m 5 '%Error' "$dir/$arm.build" || true; return 1; }
	"$dir/$arm.obj/tb" > "$dir/$arm.out" 2>&1 || { bad "$arm stopped: $(tail -1 "$dir/$arm.out")"; return 1; }
	grep '^BENCH' "$dir/$arm.out" > "$dir/$arm.log" || { bad "$arm printed nothing"; return 1; }
}
finish() { [ $fail = 0 ] && echo "$(basename "$0" .sh): PASSED" || { echo "$(basename "$0" .sh): FAILED"; exit 1; }; }
