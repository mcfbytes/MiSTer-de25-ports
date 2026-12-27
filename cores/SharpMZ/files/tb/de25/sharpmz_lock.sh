#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine, upstream's text beside the DE25-Nano's (sharpmz_regress.sh build), on all nine models with
# sharpmz_prog.py's random program in place of the monitors, so no ROM is needed. Every picture, every opcode fetch with
# its CPU cycle, every I/O access with its data, the sound, the printer line and the written disk must be the same.
#   a5    the DE25 text, from the start without another reset
#   now   the DE25 text whose reset also starts at once, as upstream's; with a menu reset at a third of the run
#   late  the DE25 text with that menu reset: the machine is stopped one clock later (de25/NOTES.md), so a difference is
#         counted and is no failure; "now" proves that nothing else makes one
# It fails too if a model did not read its disk. The tape is not used: its pauses differ (de25/NOTES.md).
# usage: tb/de25/sharpmz_lock.sh [F]   F: planted faults (on "now") in place of a5 and late, each must show
# env:   DE25_TB_OUT, SEEDS ("1 2"), FRAMES (45), JOBS (8), MODELS, DISK (200, the disk bytes a model must have read)
set -eu
cd "$(dirname "$0")/../.."
MODELS=${MODELS:-mz80k mz80c mz1200 mz80a mz700 mz1500 mz800 mz80b mz2000}
SEEDS=${SEEDS:-1 2}; FRAMES=${FRAMES:-45}; JOBS=${JOBS:-8}; FTAB=tb/de25/sharpmz_lock_faults.txt
NOW='de25/rtl/mctrl_a5.vhd|s/SYSTEM_RESET <= SYS_RST;/SYSTEM_RESET <= SYS_RST or COLD_RESET or WARM_RESET or RESET_MACHINE;/'
build() { # NAME ARM
	mkdir -p "$L/$1"; DE25_TB_OUT=$L/$1 sh tb/de25/sharpmz_regress.sh $2 build > "$L/$1.log" 2>&1 ||
		{ tail -15 "$L/$1.log"; echo "FAILED: the build of $1"; touch "$L/nobuild"; }
}
one() { # RUN BUILDDIR SEED MODEL FRAME-OF-THE-RESET
	cd "$L/run/$1.$3/verilator"; rc=0
	"$2/verilator/obj_dir_headless/Vtop" --model "$4" --fdd "$L/s$3.$1.$4.dsk" --turbo $((($3 - 1) % 4)) --stop-at-frame "$FRAMES" --warm-reset "$5" --quiet \
		--frame-log "$4.frames" --trace-io "$4.io" --trace-cpu "$4.cpu" --wav-out "$4.wav" --printer "$4.prn" > "$4.out" 2>&1 || rc=$?
	[ $rc = 0 ] || echo "simulator: $rc" >> "$4.frames"
}
if [ "${1:-}" = one ]; then L=$2; shift 2; one "$@"; exit; fi
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; L=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/sharpmz_lock; rm -rf "$L"; mkdir -p "$L"
build up upstream &
FAULT=$NOW build now "" &
if [ "${1:-}" = F ]; then
	while IFS='~' read -r n s; do FAULT="$NOW
$s" build "$n" "" & done < $FTAB
	faults=$(cut -d'~' -f1 $FTAB); runs="upr now $faults"
else build a5 "" & faults=""; runs="up a5 upr now late"; fi
wait
[ ! -f "$L/nobuild" ] || { echo "FAILED: sharpmz_lock, a build"; exit 1; }
for s in $SEEDS; do
	python3 -I tb/de25/sharpmz_prog.py "$s" "$L/s$s.mif" "$L/s$s.mzf" "$L/s$s.dsk"
	python3 -I verilator/mif2hex.py "$L/s$s.mif" "$L/s$s.hex"
	for n in $runs; do
		rst=$((FRAMES / 3))
		case $n in up) A=up/sharpmz_regress_upstream; rst=99999 ;; upr) A=up/sharpmz_regress_upstream ;;
			a5) A=a5/sharpmz_regress_build; rst=99999 ;; late) A=a5/sharpmz_regress_build ;; *) A=$n/sharpmz_regress_build ;; esac
		A=$L/$A; D=$L/run/$n.$s/verilator; mkdir -p "$D/software/mif" "$D/de25/rtl/init"; ln -s "$A/rtl" "$L/run/$n.$s/rtl"
		ln -s "$A"/verilator/software/mif/* "$D/software/mif/"; ln -s "$A"/de25/rtl/init/* "$D/de25/rtl/init/"
		ln -sf "$L/s$s.hex" "$D/software/mif/combined_mrom.mif.hex"; ln -sf "$L/s$s.hex" "$D/de25/rtl/init/combined_mrom.hex"
		for m in $MODELS; do cp "$L/s$s.dsk" "$L/s$s.$n.$m.dsk"; echo "$n $A $s $m $rst"; done
	done
done > "$L/jobs"
FRAMES=$FRAMES xargs -a "$L/jobs" -P "$JOBS" -L 1 sh tb/de25/sharpmz_lock.sh one "$L"
compare() { # RUN REFERENCE: prints what differs, returns 1 with a difference and 2 with a missing file
	r=0
	for s in $SEEDS; do for m in $MODELS; do
		U=$L/run/$2.$s/verilator/$m; X=$L/run/$1.$s/verilator/$m; w=
		for k in frames cpu io wav prn; do
			[ -f "$U.$k" ] && [ -f "$X.$k" ] || { w="$w $k:missing"; r=2; continue; }
			cmp -s "$U.$k" "$X.$k" || w="$w $k:$(diff -a "$U.$k" "$X.$k" | grep -ac '^<' || :)"
		done
		cmp -s "$L/s$s.$2.$m.dsk" "$L/s$s.$1.$m.dsk" || w="$w disk"
		[ -z "$w" ] || { echo "$1 $m seed $s, lines that differ:$w"; [ $r = 2 ] || r=1; }
	done; done
	return $r
}
fail=0
echo "model: pictures, different ones; opcodes, places; I/O reads; disk bytes read, runs that wrote the disk; bytes printed"
for m in $MODELS; do
	python3 -I - "$L" "$m" "${DISK:-200}" $SEEDS <<'EOP' || { echo "FAIL $m: too little"; fail=1; }
import sys
L, m, need, seeds = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4:]
fr, hs, op, pl, io, disk, chg, prn = 0, set(), 0, set(), 0, 0, 0, 0
port = ('io', 'R', 'FB' if m in ('mz80k', 'mz80c', 'mz1200') else 'DB')
for s in seeds:
    p = '%s/run/upr.%s/verilator/%s.' % (L, s, m)
    for l in list(open(p + 'frames'))[1:]:
        fr += 1; hs.add(l.split(',')[1])
    for l in open(p + 'cpu'):
        op += 1; pl.add(l.rsplit(',', 1)[1])
    for l in open(p + 'io'):
        f = l.split(',')
        io += f[2] == 'io'; disk += tuple(f[2:5]) == port
    prn += len(open(p + 'prn', 'rb').read())
    chg += open('%s/s%s.dsk' % (L, s), 'rb').read() != open('%s/s%s.upr.%s.dsk' % (L, s, m), 'rb').read()
print('%-6s %d, %d; %d, %d; %d; %d, %d; %d' % (m, fr, len(hs), op, len(pl), io, disk, chg, prn))
sys.exit(not (fr > 0 and len(hs) > fr // 5 and disk > need and len(pl) > 100))
EOP
done
if compare now upr; then echo "ok   now: the same with a reset"; else echo "FAIL now"; fail=1; fi
if [ -z "$faults" ]; then
	if compare a5 up; then echo "ok   a5: the same"; else echo "FAIL a5"; fail=1; fi
	compare late upr > "$L/late" || :; echo "note late: $(wc -l < "$L/late") of $(($(echo $SEEDS | wc -w) * $(echo $MODELS | wc -w))) runs differ after the reset"; cat "$L/late"
fi
for n in $faults; do
	r=0; compare "$n" upr > "$L/$n.cmp" || r=$?
	if [ $r = 1 ]; then echo "ok   fault $n: $(head -1 "$L/$n.cmp")"; else echo "FAIL fault $n: not seen, or not run"; head -3 "$L/$n.cmp"; fail=1; fi
done
[ $fail = 0 ] && echo "PASSED: sharpmz_lock ${1:-}" || { echo "FAILED: sharpmz_lock ${1:-}"; exit 1; }
