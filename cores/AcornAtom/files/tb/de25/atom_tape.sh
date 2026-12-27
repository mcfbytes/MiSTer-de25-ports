#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/atom_tape.sv and csw_in.sv with MISTER_DE25 (the file table with one write, both RAMs) in step with upstream's text, on
# random tapes of our own (atom_tapes.py), plain, gzipped and as CSW. usage: tb/de25/atom_tape.sh [SEEDS [F]]   F: planted faults too
# needs Verilator 5 on PATH; env DE25_TB_OUT (default tb/out/de25), JOBS (default 4)
set -eu
cd "$(dirname "$0")/../.."
S=${1:-3}; O=${DE25_TB_OUT:-tb/out/de25}/atom_tape; rm -rf "$O"; mkdir -p "$O"
F="rtl/gunzip.sv rtl/csw_in.sv rtl/atom_tape.sv"
for f in $F; do verilator -E -P "$f" | sed -E 's/\b(atom_tape|csw_in|gunzip|tape_status)\b/\1_up/g; /^`line/d' > "$O/up_$(basename "$f")"; done
grep -q 'module atom_tape_up' "$O/up_atom_tape.sv"; ! grep -q ftab_we "$O/up_atom_tape.sv"
build() {	# directory, atom_tape.sv
	verilator --binary --timing -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -O3 -DMISTER_DE25 --timescale 1ns/1ps --top-module atom_tape_tb -Mdir "$1" \
		tb/de25/atom_tape_tb.sv "$O"/up_*.sv rtl/gunzip.sv rtl/csw_in.sv "$2" > "$1.log" 2>&1 || { tail -20 "$1.log"; echo "FAILED: atom_tape, build"; exit 1; }
}
build "$O/obj" rtl/atom_tape.sv
i=0
while [ $i -lt "$S" ]; do
	mkdir -p "$O/t$i"; python3 -B -I tb/de25/atom_tapes.py "$O/t$i" $i > /dev/null
	for k in uef uef.gz csw rle.csw; do echo "$i $k"; done
	i=$((i + 1))
done | xargs -P "${JOBS:-4}" -L 1 sh -c '"$0/obj/Vatom_tape_tb" +in="$0/t$1/tape.$2" +seed="$1" > "$0/t$1/$2.log" 2>&1 || :' "$O"
grep -h '^FAILED\|^BAD\|Fatal' "$O"/t*/*.log | sort | uniq -c | sort -rn | head -12 || :
f=$(sed -n 's/^PASSED.* \([0-9]*\) files entered.*/\1/p' "$O"/t*/*.log | awk '{ s += $1; if ($1 > m) m = $1 } END { print s + 0, m + 0 }')
echo "files entered in all runs and the most in one: $f"
[ "${f#* }" -ge 4 ] || { echo "FAILED: atom_tape, too few files played"; exit 1; }
p=$(grep -l '^PASSED' "$O"/t*/*.log | wc -l)
[ "$p" = $((S * 4)) ] || { echo "FAILED: atom_tape, $p of $((S * 4)) runs"; exit 1; }
if [ "${2:-}" = F ]; then
	n=0
	while IFS='~' read -r name s; do
		n=$((n + 1)); mkdir -p "$O/f$n"; sed "$s" rtl/atom_tape.sv > "$O/f$n/atom_tape.sv"
		! cmp -s rtl/atom_tape.sv "$O/f$n/atom_tape.sv" || { echo "FAILED: atom_tape, fault $name changes nothing"; exit 1; }
		build "$O/f$n/obj" "$O/f$n/atom_tape.sv"
		i=0; : > "$O/f$n/log"
		while [ $i -lt "$S" ] && [ $i -lt 4 ]; do "$O/f$n/obj/Vatom_tape_tb" +in="$O/t$i/tape.uef" +seed=$i >> "$O/f$n/log" 2>&1 || :; i=$((i + 1)); done
		grep -q '^BAD' "$O/f$n/log" || { echo "FAILED: atom_tape, fault $name not seen"; exit 1; }
		echo "ok   fault $name seen"
	done <<'LIST'
one clock late~s/ftab_we = 1'b1;/ftab_we <= 1'b1;/; s/ftab_we = 1'b0;/ftab_we <= 1'b0;/
never written~s/ftab_we = 1'b1;/ftab_we = 1'b0;/
half the table~s/if (ftab_we) ftab\[nfiles\[3:0\]\]/if (ftab_we) ftab[nfiles[2:0]]/
wrong end~s/if (ftab_we) \(.*\)p_ck_off + 1'd1/if (ftab_we) \1p_ck_off + 2'd2/
LIST
fi
echo "PASSED: atom_tape, $p runs${2:+, $n faults seen}"
