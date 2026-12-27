#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core as Gameboy_DE25.qsf builds it (Gameboy.sv under MISTER_DE25), simulated with gb_core_tb.sv. Two builds:
#   port   the sources as they are
#   ref    the same with the DE10's SDRAM timing: tRCD of one clock, no save gate, the DE10's speedcontrol
# With the same cartridge both must write the same log, tick for tick: CPU writes, DMA writes, sound, frames. Then the
# margin: +extra=N hands the core the SDRAM's answer N clk_ram late; the largest N that changes nothing is printed.
# It must be 1 or more: Gameboy_DE25.sdc gives those data two clk_ram on their way to clk_sys. A third build has the port's
# SDRAM, the DE10's speedcontrol and its unregistered refresh: fast forward at double speed must go wrong there (the arm
# `fault`), and the SDRAM's read data must be seen to change off clk_sys in a savestate (the arm `ss`).
# usage: tb/de25/gb_core.sh [ARM...]   (by default all but `boot`, the real boot ROM from start to end, minutes long)
# needs GHDL 7, Verilator, a C++ compiler; env: DE25_TB_OUT (default tb/out/de25), GB_NOBUILD=1 (use the last build)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gb_core
mkdir -p "$O"; O=$(cd "$O" && pwd)
[ -n "${GB_NOBUILD:-}" ] || sh tb/de25/gb_vhdl.sh "$O"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
def sub(s, a, b):
    if s.count(a) != 1: sys.exit('gb_core: %d of %r' % (s.count(a), a))
    return s.replace(a, b)
e = qfiles.parse('Gameboy_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE') and x.value.startswith(('rtl/', 'de25/rtl/', 'de25/../rtl'))]
hdl += ['sys/video_freak.sv', 'sys/video_mixer.sv', 'sys/video_freezer.sv', 'sys/gamma_corr.sv', 'sys/scandoubler.v', 'sys/hq2x.sv', 'sys/de25/de25_sdram_clk.sv', 'sys/math.sv']
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
# the bench's taps in the top: a delay line on the SDRAM's answer, fast-forward from the bench
t = open('Gameboy.sv').read()
t = sub(t, '.ch0_dout   ( sdram_do   ),', '.ch0_dout   ( sdo_raw ),')
t = sub(t, '	.speedup     (fast_forward),', '	.speedup     (fast_forward | sdo_ff),')
t = sub(t, 'wire [15:0] sdram_do;', '''reg sdo_ff = 0; integer sdo_extra = 0; wire [15:0] sdo_raw; reg [15:0] sdo_dl [0:31];
always @(posedge clk_ram) begin sdo_dl[0] <= sdo_raw; for (int k = 1; k < 32; k++) sdo_dl[k] <= sdo_dl[k-1]; end
wire [15:0] sdram_do = sdo_extra == 0 ? sdo_raw : sdo_dl[sdo_extra-1];''')
open(O + '/top_port.sv', 'w').write(t)
open(O + '/top_ref.sv', 'w').write(sub(t, '.ch1_ok     ( save_ok ', '.ch1_ok     ( 1\'b1    '))
open(O + '/top_fault.sv', 'w').write(sub(t, '.refresh    ( sdram_refresh )', '.refresh    ( sdram_pause_refresh )'))
s = open('rtl/sdram.sv').read()
open(O + '/sdram_ref.sv', 'w').write(sub(s, "RASCAS_DELAY   = 3'd2;", "RASCAS_DELAY   = 3'd1;"))
v = open(O + '/vhdl.v').read()
sc = open(O + '/speed_de10.v').read()
i = v.index('module speedcontrol\n' if 'module speedcontrol\n' in v else 'module speedcontrol'); j = v.index('endmodule', i) + 10
sc = re.sub(r'(input  *(?:wire )?cart_act,)', r'\1 input slow_wr,', sc)
if 'slow_wr' not in sc: sys.exit('gb_core: speed_de10 port list not as expected')
open(O + '/vhdl_ref.v', 'w').write(v[:i] + sc + v[j:])
for n in ('port', 'ref', 'fault'):
    f = [x if not (n == 'ref' and x == 'rtl/sdram.sv') else O + '/sdram_ref.sv' for x in hdl]
    f += [O + '/top_%s.sv' % n, O + ('/vhdl.v' if n == 'port' else '/vhdl_ref.v')]
    open(O + '/files_' + n, 'w').write('\n'.join(dict.fromkeys(f)) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
PYEOF
python3 -B -I tb/de25/gb_mif.py "$O"
for r in "cgb" "cgb double" "dmg"; do
	# shellcheck disable=SC2086
	python3 tb/de25/gb_mkrom.py "$O/$(echo "$r" | tr -d ' ').hex" $r
done
[ -n "${GB_NOBUILD:-}" ] || for n in port ref fault; do
	# shellcheck disable=SC2046
	verilator --binary --timing -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-WIDTH -DGB_SIM $(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys \
		--top-module gb_core_tb --Mdir "$O/obj_$n" -o sim -j 1 tb/de25/gb_core_tb.sv tb/de25/gb_stubs.sv $(cat "$O/files_$n") > "$O/build_$n.log" 2>&1 ||
		{ echo "gb_core: FAIL build $n"; grep -A4 '%Error' "$O/build_$n.log" | head -40; exit 1; }
done
fails=0
sim() { n=$1 log=$2; shift 2; (cd "$O" && ./obj_$n/sim "$@" +log="$log" > "$log.out" 2>&1) || { echo "FAIL $n $*"; tail -5 "$O/$log.out"; return 1; }; }
arm() { # NAME US ARGS...: port against ref
	a=$1 us=$2; shift 2
	sim ref "$a.ref" +us="$us" "$@" && sim port "$a.port" +us="$us" "$@" || { fails=$((fails + 1)); return 0; }
	grep '^ticks' "$O/$a.port.out" | sed "s/^/     $a: /"
	# fast-forward: the port may take more time for a tick, so the logs are compared as far as both go
	x=$(wc -l < "$O/$a.port"); y=$(wc -l < "$O/$a.ref"); m=$x; [ "$y" -lt "$m" ] && m=$y
	head -n "$m" "$O/$a.ref" > "$O/cmp.a"; head -n "$m" "$O/$a.port" > "$O/cmp.b"
	if [ "$m" -gt 50 ] && cmp -s "$O/cmp.a" "$O/cmp.b" && ! grep -q 'wrong [1-9]' "$O/$a.port.out" && grep -q 'off clk_sys 0$' "$O/$a.port.out"; then echo "ok   $a: $m log lines equal (port $x, ref $y)"
	else echo "FAIL $a: $m lines; first difference:"; diff "$O/cmp.a" "$O/cmp.b" | head -4; grep -m3 '^save' "$O/$a.port.out" || :; fails=$((fails + 1)); fi
}
margin() { # NAME US ARGS...: the largest extra latency with an unchanged log
	a=$1 us=$2; shift 2
	for n in ref port; do
		sim $n "m.0" +us="$us" "$@"; ok=0
		for e in 1 2 3 4 5 6 8 10 12 14; do
			sim $n "m.x" +us="$us" +extra=$e "$@" || break
			if cmp -s "$O/m.0" "$O/m.x"; then ok=$e; else break; fi
		done
		echo "     margin $a $n: +$ok clk_ram"
		[ $n = ref ] || [ "$ok" -ge 1 ] || { echo "FAIL margin $a"; fails=$((fails + 1)); }
	done
}
C="+rom=cgb.hex +model=2" D="+rom=cgbdouble.hex +model=2" M="+rom=dmg.hex +model=1"
ss() { # what follows a savestate's load must be what followed its save
	sim port ss +us=5000 "$@" +ss=1 || { fails=$((fails + 1)); return 0; }
	grep '^ticks' "$O/ss.out"
	grep -q 'off clk_sys 0$' "$O/ss.out" || { echo "FAIL savestate: read data off clk_sys"; fails=$((fails + 1)); }
	sim fault ssf +us=5000 "$@" +ss=1 || :
	if grep -q 'off clk_sys [1-9]' "$O/ssf.out"; then echo "ok   savestate with the unregistered refresh: $(grep -o 'read data.*' "$O/ssf.out")"
	else echo "FAIL savestate: the unregistered refresh is not seen"; fails=$((fails + 1)); fi
	awk -v o="$O" '/ SAVED/{w=1;next} / LOAD$/{w=0} / LOADED/{w=2;next} w&&($2=="W"||$2=="V"){print $2,$3,$4 > (o (w==1?"/ss.a":"/ss.b"))}' "$O/ss"
	x=$(wc -l < "$O/ss.a"); y=$(wc -l < "$O/ss.b"); m=$x; [ "$y" -lt "$m" ] && m=$y
	head -n "$m" "$O/ss.a" > "$O/cmp.a"; head -n "$m" "$O/ss.b" > "$O/cmp.b"
	if [ "$m" -gt 50 ] && cmp -s "$O/cmp.a" "$O/cmp.b"; then echo "ok   savestate: $m writes after the load equal those after the save"
	else echo "FAIL savestate ($m)"; diff "$O/cmp.a" "$O/cmp.b" | head -6; fails=$((fails + 1)); fi
}
for a in ${*:-cgb dbl dmg cgb_ff dbl_ff cgb_save dbl_save ss fault m_cgb m_dbl m_cgb_ff m_dbl_ff m_cgb_save m_dbl_save}; do
	# shellcheck disable=SC2086
	case $a in
	cgb)      arm $a 36000 $C;;
	dbl)      arm $a 36000 $D;;
	dmg)      arm $a 36000 $M;;
	cgb_ff)   arm $a 16000 $C +ff=1;;
	dbl_ff)   arm $a 16000 $D +ff=1;;
	cgb_save) arm $a 36000 $C +sv=1;;
	dbl_save) arm $a 36000 $D +sv=1;;
	ss)       ss $D;;
	fault)    sim ref f.ref +us=5000 $D +ff=1; sim fault f.port +us=5000 $D +ff=1
		x=$(wc -l < "$O/f.port"); head -n "$x" "$O/f.ref" | cmp -s - "$O/f.port" && { echo "FAIL fault: not caught"; fails=$((fails + 1)); } ||
			echo "ok   fault: the DE10's speedcontrol with this SDRAM timing goes wrong";;
	m_*_ff)   x=${a%_ff}; [ "$x" = m_dbl ] && x=$D || x=$C; margin "${a#m_}" 3000 $x +ff=1;;
	m_*_save) x=${a%_save}; [ "$x" = m_dbl ] && x=$D || x=$C; margin "${a#m_}" 5000 $x +sv=1;;
	m_cgb)    margin cgb 5000 $C;;
	m_dbl)    margin dbl 5000 $D;;
	boot)     sim port boot +us=1400000 $C +boot=1; grep "^ticks\|^boot" "$O/boot.out"; grep -q 'boot ROM left 1' "$O/boot.out" || { echo "FAIL boot"; fails=$((fails + 1)); };;
	*)        echo "gb_core: no arm $a"; exit 2;;
	esac
done
[ $fails -eq 0 ] && echo "PASSED: gb_core" || { echo "FAILED: gb_core ($fails)"; exit 1; }
