#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core from upstream's text beside the DE25's (iigs_lock_tb.sv): the CPU's bus, picture, sound and disk requests must
# be the same clock for clock, on a random program of our own. No Apple ROM is used.
# usage: tb/de25/iigs_lock.sh [ARM...]    arms: std nat28 zip14 twgs none7 (all), F (planted faults in the DE25's text),
#        rdw (std, and each block RAM but the slow RAM gives a wrong word where one port reads what the other writes: must not show)
# needs Verilator 5 (--timing), git and chr.mem's font   env: CLOCKS (clk_sys, default 8000000), SEED, DE25_TB_OUT,
# T0, TN (clocks to print one by one), DE25_TB_UPSTREAM is not needed: iigs_same.py ties the text without the macro to upstream's
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "iigs_lock.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/iigs_lock; mkdir -p "$O"; O=$(cd "$O" && pwd); CLOCKS=${CLOCKS:-8000000}; SEED=${SEED:-1}; fail=0
[ -s chr.mem ] || sh de25/chr_mem.sh
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -B -I tb/de25/iigs_lock.py "$O" "$SEED"
build() { # NAME FILELIST [DEFINE]
	# shellcheck disable=SC2086
	verilator --binary --timing -j 4 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --x-assign 0 --x-initial 0 --no-assert -CFLAGS -O2 -Wno-TIMESCALEMOD --timescale-override 1ps/1ps \
		+define+MISTER_DE25 +define+IIGS_DE25_ADC=1 ${3:-} -I"$O" -I. -Irtl -Isys --top-module lock_tb -Mdir "$O/$1" -o sim $(cat "$2") vsim/sdram_tb/altddio_out.v \
		tb/de25/iigs_lock_tb.sv > "$O/$1.build" 2>&1 || { echo "FAIL build $1"; grep '%Error' "$O/$1.build" | head; return 1; }
}
arm() { # NAME: status bits
	case $1 in                                         # all: ROM3; the fast ones: no delays, or the I flag alone keeps them slow
	std|nat28) s=1000000000800;;                       # Phasor; the motors keep std at 1 MHz most of the time, nat28 runs at 2.8
	zip14) s=964800;;                                  # ZipGS, 14.3 MHz
	twgs)  s=200000096a800;;                           # TransWarp GS, 4.8 MHz, Mockingboard
	none7) s=10000973800;;                             # no card, 7.2 MHz
	esac; echo $s
}
sim() { "$O/$1/sim" +dir="$O" +rom="$([ "$2" = std ] && echo rom || echo romf)" +seed="$SEED" +status="$(arm "$2")" +clocks="$CLOCKS" +t0="${T0:--1}" +tn="${TN:-400}" > "$O/$1.$2.log" 2>&1 || echo "SUM crashed" >> "$O/$1.$2.log"; }
floor() { # LOG: every part did something
	python3 -I - "$1" "$2" "$CLOCKS" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read(); m = re.search(r'^COUNT (.*)$', t, re.M); n = int(sys.argv[3])
if not m: sys.exit('no COUNT line')
c = dict(zip(*[iter(m[1].split())] * 2)); c = {k: int(v) for k, v in c.items()}
low = {'cycles': n // 30, 'writes': n // 400, 'slow': n // 1000, 'calls': n // 40000, 'pages': 200, 'sound': n // 20000, 'lit': n // 50, 'frames': n // 400000, 'motor': n // 200, 'reads': 20, 'dwrites': 1}
if sys.argv[2] != 'std':
    low.update(dict(cycles=n // 8) if sys.argv[2] == 'nat28' else dict(fast=n // 100, stalls=n // 1000))
    del low['motor'], low['dwrites'], low['sound']      # their program leaves the disks and the speaker alone
    low['reads'] = 10
bad = [k for k in low if c[k] < low[k]]
print(m[1]); sys.exit('too little: ' + ' '.join(bad) if bad else 0)
PYEOF
}
pair() { # ARM
	sim up "$1" & sim a5 "$1" & wait
	grep '^SUM' "$O/up.$1.log" > "$O/u.$1"; grep '^SUM' "$O/a5.$1.log" > "$O/a.$1"
	if ! cmp -s "$O/u.$1" "$O/a.$1"; then echo "FAIL $1: differs, $(diff "$O/u.$1" "$O/a.$1" | grep -m1 '^<') / $(diff "$O/u.$1" "$O/a.$1" | grep -m1 '^>')"; floor "$O/a5.$1.log" "$1" || :; return 1; fi
	c=$(floor "$O/a5.$1.log" "$1") || { echo "FAIL $1: $c: too little happened"; return 1; }
	grep -q '^CHIPERRORS 0$' "$O/a5.$1.log" || { echo "FAIL $1: the chip: $(grep -m3 '^CHIP' "$O/a5.$1.log" | tr '\n' ' ')"; return 1; }
	echo "ok   $1: $(grep -c . "$O/a.$1") sums equal; $c"
}
build up "$O/up.f" +define+UP; build a5 "$O/a5.f"
if [ "${1:-}" = rdw ]; then
	mkdir -p "$O/r"; sed 's/<= mem\[address_a\]\[\(.*\)\];/<= (ABITS != 17 \&\& wren_b \&\& address_b == address_a) ? ~mem[address_a][\1] : mem[address_a][\1];/
		s/<= mem\[address_b\]\[\(.*\)\];/<= (ABITS != 17 \&\& wren_a \&\& address_a == address_b) ? ~mem[address_b][\1] : mem[address_b][\1];/' de25/rtl/ram_a5.sv > "$O/r/ram_a5.sv"
	[ "$(grep -c '? ~mem' "$O/r/ram_a5.sv")" = 2 ] || { echo "FAIL rdw: the edit"; exit 1; }
	sed "s#^de25/rtl/ram_a5.sv\$#$O/r/ram_a5.sv#" "$O/a5.f" > "$O/r/list"; build a5 "$O/r/list"
	pair std || fail=1
elif [ "${1:-}" = F ]; then
	pair std || { echo "FAILED: iigs_lock F, the unfaulted text"; exit 1; }
	pair zip14 || { echo "FAILED: iigs_lock F, the unfaulted text"; exit 1; }
	i=0
	while IFS='^' read -r a name file expr; do
		i=$((i + 1)); d=$O/f$i; mkdir -p "$d"
		case $file in rtl/*|Apple*) src=$O/a5/$file;; *) src=$file;; esac
		sed "$expr" "$src" > "$d/$(basename "$file")"
		if cmp -s "$src" "$d/$(basename "$file")"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		sed "s#^$src\$#$d/$(basename "$file")#" "$O/a5.f" > "$d/list"
		build "f$i.o" "$d/list" < /dev/null || { fail=1; continue; }
		sim "f$i.o" "$a" < /dev/null; grep '^SUM' "$O/f$i.o.$a.log" > "$d/s" || :
		if [ "$(grep -c . "$d/s")" -lt 5 ]; then echo "FAIL fault $name: did not run"; fail=1
		elif cmp -s "$O/u.$a" "$d/s"; then echo "FAIL fault $name: not seen"; fail=1
		else echo "ok   fault $name: $(diff "$O/u.$a" "$d/s" | grep -m1 '^>' | cut -c1-150)"; fi
	done <<'FAULTS'
std^slow RAM port B a clock late^rtl/iigs.sv^s/\.address_b(slow_b_addr)/.address_b(slow_b_q)/;s/^bram #(.widthad_a(17)) slowram/reg [16:0] slow_b_q; always @(posedge CLK_14M) slow_b_q <= slow_b_addr;\n&/
std^RAM port B does not write^de25/rtl/bram_a5.sv^s/wren_b \& enable_b/1'b0/
std^microcode's reset row^rtl/65C816/mcode.sv^s/idle <= (STATE == 4'b0000)/idle <= 1'b0/
zip14^cache lane written with the other byte's enable^rtl/sdram_cache.sv^s/lane_hi (\.clk(clk), \.we(we_hi)/lane_hi (.clk(clk), .we(we_lo)/
std^SDRAM word one state early^rtl/sdram_burst.sv^s/serving == 2'd3 && state == STATE_LDAT0/serving == 2'd3 \&\& state == STATE_RDAT0/
zip14^write acknowledged too early^rtl/sdram_burst.sv^s/if (we && state == STATE_CONT - {4'd0, late})/if (we \&\& state == STATE_START)/
FAULTS
else
	for a in ${*:-std nat28 zip14 twgs none7}; do pair "$a" || fail=1; done
fi
if [ $fail = 0 ]; then echo "PASSED: iigs_lock ${*:-all}, seed $SEED, $CLOCKS clocks"; else echo "FAILED: iigs_lock"; exit 1; fi
