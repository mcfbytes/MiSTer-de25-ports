#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole console, upstream's text against the DE25 text (tb/de25/scv_lockstep_tb.sv): two Verilator builds run the same
# made-up program (scv_prog.py), and their traces of picture, sound and CPU bus must be the same on every clock.
# The DE25 RAM forms return wrong data where an M20K's answer is don't-care (SCV_A5_RDW_BAD). VIVADO leaves out
# upd7800.sv's $fatal on an illegal opcode, which random code meets. Registers and RAM start at 0 in both.
# Then planted faults, which also measure the margin: the two reads that this port made registered (boot ROM, decode
# table) come N clocks later still. N = 0 must change nothing, N = 28 must change the trace, and the smallest N that
# does is printed, with a floor below which the check fails.
# usage: tb/de25/scv_lockstep.sh [SEEDS [CLOCKS [CODES]]]   (6 seeds of 4000000 clocks, about 8 frames; 300 code runs of 600000)
# env:   DE25_TB_OUT (default tb/out/de25), DE25_TB_BASE (default 16e5bf7), DE25_TB_BASEDIR (upstream's files, where its
#        history is not at hand: git archive 16e5bf7 rtl | tar -x -C DIR)   needs Verilator 5, a C++ compiler, python3
set -eu
cd "$(dirname "$0")/../.."
SEEDS=${1:-6}; CLOCKS=${2:-4000000}; CODES=${3:-300}; BASE=${DE25_TB_BASE:-16e5bf7}
O=${DE25_TB_OUT:-tb/out/de25}/scv_lockstep; mkdir -p "$O"; O=$(cd "$O" && pwd)
TOP=$PWD
rm -rf "$O/de10" "$O/fault"; mkdir -p "$O/de10" "$O/fault/de25"
if [ -n "${DE25_TB_BASEDIR:-}" ]; then mkdir "$O/de10/rtl"; cp -R "$DE25_TB_BASEDIR/rtl/scv" "$O/de10/rtl/"
else git archive "$BASE" rtl/scv | tar -x -C "$O/de10"; fi
cp -R rtl "$O/fault/rtl"; cp -R de25/rtl "$O/fault/de25/rtl"
python3 -I - "$O/fault/rtl/scv/upd7800" <<'PYEOF'
import sys
def edit(f, old, new):
    s = open(f).read()
    assert s.count(old) == 1, 'the text has moved: ' + old
    open(f, 'w').write(s.replace(old, new))
LATE = '''%(t)s late_q [0:31];
int late_n;
initial if (!$value$plusargs("%(p)s=%%d", late_n)) late_n = 0;
always @(posedge %(c)s) begin
  late_q[1] <= %(s)s;
  for (int i = 2; i < 32; i++) late_q[i] <= late_q[i-1];
end
'''
edit(sys.argv[1] + '/upd7801.sv', 'assign DB = rbuf;\n',
     LATE % dict(t='logic [7:0]', p='romlate', c='INIT_CLK', s='rbuf') + 'assign DB = late_n == 0 ? rbuf : late_q[late_n];\n')
edit(sys.argv[1] + '/upd7800.sv', 'always @(posedge CLK) ird <= ird_lut[ir];\n',
     's_ird ird_r;\n' + LATE % dict(t='s_ird', p='irdlate', c='CLK', s='ird_r') +
     'always @(posedge CLK) ird_r <= ird_lut[ir];\nalways @* ird = late_n == 0 ? ird_r : late_q[late_n];\n')
PYEOF
HDL='rtl/scv/scv_pkg.sv rtl/scv/scv.sv rtl/scv/hmi2key.sv rtl/scv/cart.sv rtl/scv/cart_id.sv rtl/scv/cart_mapper.sv
rtl/scv/cart_rom.sv rtl/scv/cart_ram.sv rtl/scv/upd7800/upd7800.sv rtl/scv/upd7800/upd7801.sv
rtl/scv/epochtv1/epochtv1.sv rtl/scv/upd1771c/upd1771c.sv'
build() {   # NAME DIR EXTRA...: verilates DIR's console into $O/obj_NAME/sim
	name=$1 dir=$2; shift 2
	# shellcheck disable=SC2086
	(cd "$dir" && verilator --binary -j 1 --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style -DVIVADO --x-assign 0 --x-initial 0 \
		-Irtl/scv/upd7800 --top-module scv_lockstep_tb -Mdir "$O/obj_$name" -o sim $HDL "$@" "$TOP/tb/de25/scv_lockstep_tb.sv") \
		> "$O/build_$name.log" 2>&1 || { tail -20 "$O/build_$name.log"; echo "scv_lockstep: FAIL, the $name build"; exit 1; }
}
build de10 "$O/de10" rtl/scv/epochtv1/dpram.sv
build de25 "$TOP" -DMISTER_DE25 -DSCV_A5_RDW_BAD de25/rtl/scv_ram_a5.sv
build fault "$O/fault" -DMISTER_DE25 -DSCV_A5_RDW_BAD de25/rtl/scv_ram_a5.sv
sim() {     # NAME SEED ARGS...
	name=$1 seed=$2; shift 2
	"$O/obj_$name/sim" "+boot=$O/boot$seed.hex" "+cart=$O/cart$seed.hex" "+trace=$O/$name$seed.txt" "$@" > "$O/$name$seed.log" 2>&1 ||
		{ tail -5 "$O/$name$seed.log"; echo "scv_lockstep: FAIL, the $name run of seed $seed"; exit 1; }
}
fail=0; s=1
while [ "$s" -le "$SEEDS" ]; do
	# by turns: 32K + 8K RAM, 128K + 4K RAM, and the mapper found from the size (8K); palettes and overscan masks
	case $((s % 3)) in 1) map=4 len=32768;; 2) map=7 len=131072;; 0) map=0 len=8192;; esac
	args="+cartlen=$len +map=$map +pal=$((s % 2)) +osc=$((s % 3)) +clocks=$CLOCKS"
	python3 -I tb/de25/scv_prog.py "$s" "$len" "$O"
	# shellcheck disable=SC2086
	{ sim de10 "$s" $args; sim de25 "$s" $args; }
	lines=$(wc -l < "$O/de25$s.txt")
	if [ "$lines" -lt $((CLOCKS / 4096)) ]; then echo "FAIL seed $s: a trace of $lines lines"; fail=1
	elif cmp -s "$O/de10$s.txt" "$O/de25$s.txt"; then echo "ok   seed $s, mapper $map: the same for $CLOCKS clocks; $(grep COVER "$O/de25$s.log")"
	else
		echo "FAIL seed $s: the traces part in the 4096 clocks before the first of these lines (+from=, +to= print each clock):"
		diff "$O/de10$s.txt" "$O/de25$s.txt" | head -4; fail=1
	fi
	# only a cartridge with RAM can count writes to it; every other kind of write and the sprites must be there
	grep COVER "$O/de25$s.log" | grep -Eq '(wram|vram|bgm|oam|reg|apu|sprite) 0( |$)' && { echo "FAIL seed $s: something was never reached"; fail=1; }
	s=$((s + 1))
done
# short runs of legal random code: the decode table and the sound chip's program, opcode by opcode
c=1
while [ "$c" -le "$CODES" ]; do
	python3 -I tb/de25/scv_prog.py "$((1000 + c))" 8192 "$O" code
	for b in de10 de25; do sim $b "$((1000 + c))" +cartlen=8192 +map=1 "+clocks=600000"; done
	cmp -s "$O/de10$((1000 + c)).txt" "$O/de25$((1000 + c)).txt" || { echo "FAIL code seed $c: the traces part"; fail=1; }
	c=$((c + 1))
done
python3 -I - "$O" "$SEEDS" "$CODES" <<'PYEOF' || fail=1
import re, sys
O, seeds, codes = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
seen = snd = words = 0
for s in [*range(1, seeds + 1), *range(1001, 1001 + codes)]:
    t = open('%s/de25%d.log' % (O, s)).read()
    seen |= int(re.search(r'IRSEEN (\w+)', t).group(1), 16)
    m = re.search(r'sound changes (\d+), sound program words (\d+)', t)
    snd += int(m.group(1)); words = max(words, int(m.group(2)))
legal = {int(x, 16) for x in re.findall(r"ird_lut\['h(\w+)\] = \{UA_(?!IDLE)", open('rtl/scv/upd7800/uc-ird.svh').read())}
got = sum(seen >> x & 1 for x in legal)
ok = snd >= 1000 and got * 100 >= 90 * len(legal)
print('%s %d code runs the same; opcodes run %d of %d; sound changes %d, sound program words %d of 512' %
      ('ok  ' if ok else 'FAIL coverage:', codes, got, len(legal), snd, words))
print('     opcodes never run:', ' '.join('%03X' % x for x in sorted(legal) if not seen >> x & 1) or 'none')
sys.exit(not ok)
PYEOF
margin() {  # PLUSARG FLOOR: the smallest N that changes the trace of seed 1
	for n in 0 1 2 3 4 5 6 8 10 12 14 16 18 20 22 24 26 28; do
		sim fault 1 +cartlen=32768 +map=4 +pal=1 +osc=1 "+clocks=$CLOCKS" "+$1=$n"
		cmp -s "$O/de101.txt" "$O/fault1.txt" || break
		same=$n
		[ "$n" != 28 ] || { echo "FAIL $1: 28 clocks more were not seen"; fail=1; return; }
	done
	if [ "$n" = 0 ]; then echo "FAIL $1: the trace changes with no fault at all"; fail=1
	elif [ "$same" -lt "$2" ]; then echo "FAIL $1: $n clocks more change the trace, $2 should not"; fail=1
	else echo "ok   planted fault $1: found at $n clocks more, $same clocks more change nothing"; fi
}
margin romlate 5
margin irdlate 1
[ $fail = 0 ] && echo "scv_lockstep: PASS" || { echo "scv_lockstep: FAIL"; exit 1; }
