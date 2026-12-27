#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole console from the DE10 text and from the DE25 text (cv_lock_tb.sv): every output must agree on every clock, in seven settings.
# usage: tb/de25/cv_lock.sh [CLOCKS]   needs GHDL 4 and verilator 5 on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000000}
for t in ghdl verilator; do command -v $t >/dev/null || { echo "cv_lock.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/cv_lock; rm -rf "$O"; mkdir -p "$O"
V=rtl/vdp18
for s in 1 2 3; do python3 -I tb/de25/cv_lock_rom.py $s > "$O/rom$s.hex"; done
netlist() { # SIDE HOR_VERT: the core file is the copy on both sides (upstream's lacks a word GHDL wants), the counters are not
	mkdir -p "$O/$1"
	G="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$O/$1"
	# shellcheck disable=SC2086
	ghdl -a $G rtl/t65/T65_Pack.vhd rtl/t65/T65_ALU.vhd rtl/t65/T65_MCode.vhd rtl/t65/T65.vhd $V/vdp18_pack-p.vhd $V/vdp18_col_pack-p.vhd \
		$V/vdp18_clk_gen.vhd "$2" $V/vdp18_ctrl.vhd $V/vdp18_cpuio.vhd $V/vdp18_addr_mux.vhd $V/vdp18_pattern.vhd $V/vdp18_sprite.vhd \
		$V/vdp18_col_mux.vhd de25/rtl/vdp18_core_a5.vhd
	for e in t65 vdp18_core; do
		# shellcheck disable=SC2086
		ghdl --synth $G --out=verilog $e > "$O/$1/$e.v" 2> "$O/$1/$e.err" || { cat "$O/$1/$e.err"; exit 1; }
	done
	python3 -I - "$O/$1" <<'P'
import re
import sys
d = sys.argv[1]
t = open(d + '/t65.v').read()
v = open(d + '/vdp18_core.v').read()
use = re.search(r'^T65 m6502\s*\((.*?)^\);', open('rtl/cr_top.sv').read(), re.M | re.S).group(1)
t, j = re.subn(r'(?mi)^module t65\b', 'module t65_nl', t)          # GHDL 7 keeps the entity's capitals
hdr = re.search(r'(?m)^module t65_nl\s*\((.*?)\);', t, re.S).group(1)
ports = re.findall(r'(input|output)\s+(?:wire\s+)?(\[[^]]+\])?\s*(\w+)', hdr)
spell = {u.lower(): u for u in re.findall(r'\.(\w+)', use)}
wrap = 'module T65 (%s);\nt65_nl nl(%s);\nendmodule\n' % (
    ', '.join('%s wire %s %s' % (a, r, spell.get(n.lower(), n)) for a, r, n in ports),
    ', '.join('.%s(%s)' % (n, spell.get(n.lower(), n)) for _, _, n in ports))
v, k = re.subn(r'(?mi)^module vdp18_core\b', 'module vdp18_core #(parameter compat_rgb_g = 0)', v)
assert ports and j == k == 1
open(d + '/nl.v', 'w').write('`begin_keywords "1364-2005"\n' + t + v + wrap + '`end_keywords\n')
P
}
build() { # NAME SIDE CR_TOP DEFINES
	n=$1; s=$2; c=$3; shift 3
	verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT --x-assign 0 --x-initial 0 -CFLAGS -O2 \
		"$@" --top-module cv_lock_tb --Mdir "$O/$n" tb/de25/cv_lock_tb.sv "$O/$s/nl.v" "$c" rtl/pia6520.v rtl/sn76489/jt89.v rtl/sn76489/jt89_vol.v \
		rtl/sn76489/jt89_tone.v rtl/sn76489/jt89_noise.v rtl/sn76489/jt89_mixer.v > "$O/$n.build" 2>&1 || { tail -30 "$O/$n.build"; echo "FAILED: cv_lock, build $n"; exit 1; }
}
netlist up $V/vdp18_hor_vert.vhd
netlist a5 de25/rtl/vdp18_hor_vert_a5.vhd
# upstream's cr_top.sv with the one word Verilator insists on in l74ls139 (de25/NOTES.md, "Quartus Prime Pro")
sed 's/^\toutput o\([0-3]\)/\toutput logic o\1/' rtl/cr_top.sv > "$O/cr_up.sv"
sed 's/pa_keep <= pa_mask;/pa_keep <= pa_ddr \& pia_pa;/' rtl/cr_top.sv > "$O/cr_level.sv"
sed 's/\.is_pal_g       ({31.d0, pal})/.is_pal_g       (32'"'"'d0)/' rtl/cr_top.sv > "$O/cr_nopal.sv"
for f in up level nopal; do cmp -s rtl/cr_top.sv "$O/cr_$f.sv" && { echo "FAILED: cv_lock, no edit in cr_$f.sv"; exit 1; }; done
build de10 up "$O/cr_up.sv"
build de25 a5 rtl/cr_top.sv -DMISTER_DE25
build f_level a5 "$O/cr_level.sv" -DMISTER_DE25
build f_nopal a5 "$O/cr_nopal.sv" -DMISTER_DE25
for k in 1 4 12 16 20 24; do build f_stale$k a5 rtl/cr_top.sv -DMISTER_DE25 -DCV_FAULT_STALE=$k; done
sim() { "$O/$1/Vcv_lock_tb" "+CLOCKS=$N" "+ROM=$O/rom$2.hex" $3 2>&1 | grep '^H\|^COVER\|^OPEN\|^DONE\|%Error' > "$O/$1.$4.log" || :; grep -q '^DONE' "$O/$1.$4.log"; }
rc=0
i=0
while read -r rom args; do
	i=$((i + 1))
	sim de10 "$rom" "$args" $i & p=$!
	sim de25 "$rom" "$args" $i && wait $p || { echo "FAIL $i: a run did not end"; tail -3 "$O/de10.$i.log" "$O/de25.$i.log"; rc=1; continue; }
	if cmp -s "$O/de10.$i.log" "$O/de25.$i.log"; then echo "ok   $i: program $rom $args, $N clocks equal"; else
		echo "FAIL $i: program $rom $args"; diff "$O/de10.$i.log" "$O/de25.$i.log" | head -4; rc=1; fi
	grep '^COVER\|^OPEN' "$O/de25.$i.log"
	# setting 7's memory map hides the BIOS (upstream's, de25/NOTES.md): the processor runs in empty RAM there
	[ $i = 7 ] || awk -v n="$N" '/^COVER/ { gsub(",", ""); if ($6 < n / 20000 || $10 < n / 200000 || $13 < n / 200000) exit 1 }' "$O/de25.$i.log" || { echo "FAIL $i: the program does too little"; rc=1; }
done <<L
1 +PAL=0 +BORDER=0 +SIZE=ffff +BANK=3 +PAGE0=1
2 +PAL=1 +BORDER=1 +SIZE=ffff +BANK=3 +PAGE0=0
3 +PAL=0 +BORDER=1 +SIZE=1fff +BANK=0 +PAGE0=0
1 +PAL=1 +BORDER=0 +SIZE=47ff +BANK=0 +PAGE0=0
2 +PAL=0 +BORDER=0 +SIZE=17ff +BANK=1 +PAGE0=1
3 +PAL=1 +BORDER=0 +SIZE=27ff +BANK=0 +PAGE0=0
1 +PAL=0 +BORDER=1 +SIZE=ffff +BANK=3 +PAGE0=2
L
# faults, in setting 2 (5 million clocks show them); `stale N`: the byte stays open N clocks after the write
for f in f_level f_nopal f_stale1 f_stale4 f_stale12 f_stale16 f_stale20 f_stale24; do
	sim $f 2 "+PAL=1 +BORDER=1 +SIZE=ffff +BANK=3 +PAGE0=0" 2 || { echo "FAIL $f did not end"; rc=1; continue; }
	d=$(diff "$O/de10.2.log" "$O/$f.2.log" | grep -m1 '^< H' || :)
	if [ -n "$d" ]; then echo "     $f: differs, first by clock $(echo "$d" | cut -d' ' -f3)"; else echo "     $f: no difference"; fi
	case $f in f_level | f_nopal | f_stale24) [ -n "$d" ] && echo "ok   fault $f caught" || { echo "FAIL fault $f not caught"; rc=1; };; esac
done
[ $rc = 0 ] && echo "PASSED: cv_lock.sh" || { echo "FAILED: cv_lock.sh"; exit 1; }
