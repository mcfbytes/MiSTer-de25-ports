#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine (rtl/archimedes_top.v: ARM, cache, MEMC, VIDC, IOC, disks) in lockstep: upstream's text and this board's,
# each its own Verilator model, run the same random ARM program (archie_lock_prog.py) and must give the same bus cycles,
# pixels, sound and ports in every clock. Planted faults must each differ. sd_lba is left out: it is held here, by design.
# usage: tb/de25/archie_lock.sh [SEEDS [CLOCKS]]   (default "1 2 3 4" 20000000)   env: DE25_TB_OUT, ARCHIE_BASEDIR as archie_text.py
set -eu
cd "$(dirname "$0")/../.."
SEEDS=${1:-1 2 3 4}; CLOCKS=${2:-20000000}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/archie_lock.XXXXXX")
python3 -I tb/de25/archie_lock.py "$O"
build() { # NAME FILELIST DEFINES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 4 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-TIMESCALEMOD \
		--timescale 1ns/1ps --top-module lock_tb --Mdir "$O/$1.obj" $3 -I"$(dirname "$(head -1 "$2")")" tb/de25/archie_lock_tb.sv -f "$2" > "$O/$1.build" 2>&1 \
		|| { grep -m5 '%Error' "$O/$1.build" || tail -5 "$O/$1.build"; echo "FAILED: archie_lock, $1 was not built"; exit 1; }
}
(build up "$O/up.f" "") & a=$!; (build a5 "$O/a5.f" -DMISTER_DE25) & b=$!; wait $a; wait $b
run() { "$O/$1.obj/Vlock_tb" +rom="$O/$2.hex" +seed="$2" +clocks="$CLOCKS" 2>&1 | grep '^[HN] \|^END' > "$O/$1.$2.log" || :; }
fail=0
for s in $SEEDS; do python3 -I tb/de25/archie_lock_prog.py "$s" "$O/$s.hex"; run up "$s" & run a5 "$s" & done; wait
for s in $SEEDS; do
	grep '^N' "$O/a5.$s.log" || :
	python3 -I tb/de25/archie_lock.py "$O" cover "$O/a5.$s.log" || fail=1
	if ! grep -q '^END' "$O/up.$s.log" || ! grep -q '^END' "$O/a5.$s.log"; then echo "FAIL seed $s: a model did not finish"; fail=1
	elif cmp -s "$O/up.$s.log" "$O/a5.$s.log"; then echo "ok   seed $s: $(grep -c '^H' "$O/a5.$s.log") hashes equal"
	else echo "FAIL seed $s: differs from $(diff "$O/up.$s.log" "$O/a5.$s.log" | sed -n 2p)"; fail=1; fi
done
s=${SEEDS%% *}; n=0
for f in $(python3 -I tb/de25/archie_lock.py "$O" faults); do
	n=$((n + 1)); (build "$f" "$O/$f.f" -DMISTER_DE25); run "$f" "$s"
	if ! grep -q '^H' "$O/$f.$s.log"; then echo "FAIL fault $f: did not run"; fail=1
	elif cmp -s "$O/up.$s.log" "$O/$f.$s.log"; then echo "FAIL fault $f: not seen"; fail=1
	else echo "ok   fault $f: from hash $(diff "$O/up.$s.log" "$O/$f.$s.log" | sed -n 2p | cut -d' ' -f3)"; fi
done
[ $fail = 0 ] && echo "PASSED: archie_lock, seeds $SEEDS of $CLOCKS clocks, $n planted faults seen" || { echo "FAILED: archie_lock"; exit 1; }
