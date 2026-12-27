#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's memory benches (rtl/mem/TESTBENCH) on the DE25 text, against the board's chip: IS42VM16320G-6, tRFC 80 ns,
# tWR 15 ns, no tRAS lock-out on auto-precharge, ten column bits. The DE10 text runs too, with upstream's own model.
# Every change is made in copies. "phases" runs the whole CPU at ten phases between the chipset's and the SDRAM's clock and
# compares the wait states of both texts. "faults" plants errors that must fail with the message they cause.
# Needs verilator 5 on PATH, about 2 GB below DE25_TB_OUT.
# usage: tb/de25/pcxt_sdram.sh [NAME|phases|faults]   NAME: benches matching it; without an argument everything
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxt_sdram; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
command -v verilator >/dev/null || { echo "pcxt_sdram.sh: needs verilator" >&2; exit 2; }
# The benches declare variables with a value inside clocked blocks and mean a new value each time; IEEE 1800 (6.21) makes them
# static, set once, and Verilator 5.053 does that: "automatic" says what upstream meant. Bench files only.
tree() { mkdir -p "$O/$1"; cp -r rtl vendor platform de25 "$O/$1/"; python3 -I - "$O/$1/rtl/mem/TESTBENCH" <<'PYEOF'
import glob, re, sys
n = 0
for f in glob.glob(sys.argv[1] + '/*.sv'):
    s = open(f).read()
    s, k = re.subn(r'^( {5,})((?:int(?: unsigned)?|longint|logic(?: *\[[^]]+\])?) +\w+ *= )', r'\1automatic \2', s, flags=re.M)
    n += k; open(f, 'w').write(s)
assert n == 26, n
# rom_loader_tb reads ioctl_wait on the very edge that takes ioctl_download, before the loader could raise it: whether the first
# word is lost depends on the simulator's order. hps_io sends the first word many clocks later; one more clock says so
f = sys.argv[1] + '/rom_loader_tb.sv'; s = open(f).read()
a = 'ioctl_download <= 1;\n        @(posedge clock);\n'
assert s.count(a) == 2
open(f, 'w').write(s.replace(a, a.replace('@(', 'repeat (2) @(')))
# the CPU starts at one time in both texts, whatever the chip's start-up and the clearing took: then the CGA's phase is the same
f = sys.argv[1] + '/sys_video_tb.sv'; s = open(f).read()
a = '        else reset_cpu <= 1\'b0;\n'
assert s.count(a) == 1
s = s.replace(a, '        else if ($realtime > 8.0e6) begin\n            if (reset_cpu && $realtime > 8.0001e6) err("the start-up took more than 8 ms");\n            reset_cpu <= 1\'b0;\n        end\n')
open(f, 'w').write(s)
PYEOF
}
strict() { python3 -I - "$1" <<'PYEOF'
import re, sys
R = sys.argv[1] + '/'
def edit(f, *subs):
    s = open(R + f).read()
    for a, b in subs:
        assert s.count(a) == 1, (f, a, s.count(a))
        s = s.replace(a, b)
    open(R + f, 'w').write(s)
edit('rtl/mem/TESTBENCH/sdram_model.sv',
     ('T_WR  = 14.0,', 'T_WR  = 15.0,'), ('T_RFC = 60.0,', 'T_RFC = 80.0,'),
     ('if (pre < t_act[ba] + T_RAS) pre = t_act[ba] + T_RAS;   // tRAS lock-out',
      'if (pre < t_act[ba] + T_RAS - 0.01) fail($sformatf("tRAS bank %0d: auto-precharge at %.2f", ba, pre - t_act[ba]));'),
     ('                ap  = a[10];\n', '                ap  = a[10];\n                if (a[9]) fail("column bit 9 set");\n'))
# two more clocks for a request that meets a refresh: these benches ask every 10 to 20 clocks, the machine every 48 or more
edit('rtl/mem/TESTBENCH/sdram_arbiter_tb.sv', ('(SAME_BANK ? 31 : 16)', '(SAME_BANK ? 33 : 18)'))
# the whole-machine benches read the files the DE25 project reads
f = 'rtl/mem/TESTBENCH/sys_video_files.lst'
s = open(R + f).read()
for a, b in (('rtl/common/simple_fifo.v', 'de25/rtl/simple_fifo_a5.v'),
             ('vendor/pc_common/rtl/ega/UM6845R.v', 'de25/rtl/UM6845R_a5.v'),
             ('vendor/pc_common/rtl/ega/ega_fb_capture.v', 'de25/rtl/ega_fb_capture_a5.v'),
             ('vendor/pc_common/rtl/ega/ega_fb_readout.v', 'de25/rtl/ega_fb_readout_a5.v'),
             ('vendor/pc_common/rtl/ega/video_monochrome_converter.sv', 'de25/rtl/video_monochrome_converter_a5.sv'),
             ('vendor/pc_common/rtl/ega/video_scandoubler.v', 'de25/rtl/video_scandoubler_a5.v')):
    assert s.count(a) == 1, a
    s = s.replace(a, b)
pk = ''.join('rtl/KFPC-XT/HDL/%s/HDL/%s_Common_Package.svh\n' % (k, k) for k in ('KF8237', 'KF8259'))
open(R + f, 'w').write(pk + s)
PYEOF
}
run() { # TREE FLAGS NAME
	rc=0; VFLAGS=$2 TB_BUILD="$O/$1.build" bash "$O/$1/rtl/mem/TESTBENCH/run_tests.sh" ${3:+"$3"} > "$O/$1.log" 2>&1 || rc=$?
	return $rc
}
what=${1:-all}; f=0
case $what in all) name= ;; phases|faults) name=none ;; *) name=$what ;; esac
tree de10; tree de25; strict "$O/de25"
if [ "$what" != phases ] && [ "$what" != faults ]; then
	run de10 "" "$name" || { echo "FAIL the DE10 text with upstream's model"; f=1; }
	run de25 -DMISTER_DE25=1 "$name" || { echo "FAIL the DE25 text with the board's chip"; f=1; }
	for t in de10 de25; do echo "== $t"; cat "$O/$t.log"
		grep -q '^mem: 0 passed' "$O/$t.log" && { echo "FAIL $t: nothing ran"; f=1; }; done
	# the whole machine takes the same time at the two speeds that software counts on
	for b in sys_video_4_77 sys_video_7_16; do
		[ -f "$O/de10.build/$b.log" ] || continue
		t0=$(sed -n 's/.*program finished after \([0-9]* us\).*/\1/p' "$O/de10.build/$b.log")
		t1=$(sed -n 's/.*program finished after \([0-9]* us\).*/\1/p' "$O/de25.build/$b.log")
		if [ -n "$t0" ] && [ "$t0" = "$t1" ]; then echo "ok   $b: the program took $t1 with both texts"
		else echo "FAIL $b: the program took $t0 on the DE10, $t1 here"; f=1; fi
	done
fi
if [ "$what" = phases ] || [ "$what" = all ]; then
	# in the machine the two clocks drift through every phase: ten of them, 0 to 7857 ps
	for b in e2e_optB_8088 e2e_optB_8086 e2e_mph_check; do
		run de10 "" $b || { echo "FAIL $b, the DE10 text"; f=1; }
		run de25 -DMISTER_DE25=1 $b || { echo "FAIL $b, the DE25 text"; f=1; }
		for t in de10 de25; do for p in 0 873 1746 2619 3492 4365 5238 6111 6984 7857; do
			(cd "$O/$t.build/$b" && ./sim +phase=$p) > "$O/$t.$b.$p.log" 2>&1 || :
		done; done
	done
	python3 -I - "$O" <<'PYEOF' || f=1
import re, sys
O = sys.argv[1]; bad = 0
def read(t, b, p):
    # speed: (CPU clocks, {strobe length: number}) of the new memory path
    s = open('%s/%s.%s.%d.log' % (O, t, b, p)).read(); r = {}
    ok = 'RESULT: PASS' in s
    for m in re.finditer(r'(?m)^\s*(4\.77 MHz|7\.16 MHz|9\.54 MHz|Max)\s+ref (\d+)\s+CPU clocks, new (\d+).*\n.*new: (.*)$', s):
        r[m.group(1)] = (int(m.group(3)), {int(a): int(n) for a, n in re.findall(r'(\d+):(\d+)', m.group(4))})
    return ok and len(r) == 4, r
total = {}
for b in ('e2e_optB_8088', 'e2e_optB_8086', 'e2e_mph_check'):
    for p in range(0, 8730, 873):
        x = {t: read(t, b, p) for t in ('de10', 'de25')}
        for t in x:
            if not x[t][0]: bad += 1; print('FAIL %s, %s, phase %d ps: the bench failed' % (b, t, p))
        a, c = x['de10'][1], x['de25'][1]
        for v in ('4.77 MHz', '7.16 MHz'):
            if a.get(v) != c.get(v): bad += 1; print('FAIL %s, phase %d ps, %s: DE10 %s, DE25 %s' % (b, p, v, a.get(v), c.get(v)))
        for v in ('9.54 MHz', 'Max'):
            for t in x:
                clk, h = x[t][1].get(v, (0, {})); w = total.setdefault((b, v, t), [0, 0, 0, 0])
                w[0] += clk; w[1] += sum(n for l, n in h.items() if l > 2); w[2] = max([w[2]] + list(h)); w[3] += sum(h.values())
for (b, v, t), w in sorted(total.items()):
    if t == 'de10':
        d = total[b, v, 'de25']
        print('%-14s %-8s ten phases: DE10 %d CPU clocks, %d of %d strobes with waits, longest %d; DE25 %d, %d of %d, %d'
              % (b, v, w[0], w[1], w[3], w[2], d[0], d[1], d[3], d[2]))
# 9.54 MHz: the DE10 text itself waits now and then, at instants set by the refresh; the DE25 text may not do it more
w, d = (sum(total[b, '9.54 MHz', t][1] for b in ('e2e_optB_8088', 'e2e_optB_8086', 'e2e_mph_check')) for t in ('de10', 'de25'))
print('9.54 MHz, all: strobes with waits: DE10 %d, DE25 %d' % (w, d))
if d > w: bad += 1; print('FAIL more wait states than the DE10 at 9.54 MHz')
if not bad: print("ok   4.77 and 7.16 MHz: the CPU's clocks and strobes are the DE10's at every phase")
sys.exit(1 if bad else 0)
PYEOF
fi
plant() { # NAME FILE SED BENCH MESSAGE: the edited copy must differ and the bench must fail with MESSAGE
	rm -rf "$O/bad" "$O/bad.build"; tree bad; strict "$O/bad"
	sed "$3" "$2" > "$O/bad/$2"
	if cmp -s "$2" "$O/bad/$2"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	if run bad -DMISTER_DE25=1 "$4"; then echo "FAIL fault '$1' not caught"; f=1
	elif grep -qE "$5" "$O/bad.log"; then echo "ok   fault caught: $1:$(grep -m1 -E "$5" "$O/bad.log")"
	else echo "FAIL fault '$1' fails without its message"; tail -8 "$O/bad.log"; f=1; fi
}
if [ "$what" = faults ] || [ "$what" = all ]; then
	for b in sdram_ctrl arbiter_pcxt_egatext; do run de25 -DMISTER_DE25=1 $b || { echo "FAIL $b without a fault"; f=1; }; done
	C=platform/mister/sdram_ctrl.sv
	plant "tRFC of 8 clocks"          $C 's/T_RFC = 10;/T_RFC = 8; /' sdram_ctrl 'inside tRFC|not precharged|early'
	plant "a one-word read sent once" $C 's/ ? 3.d2 : op_n;/ ? 3'"'"'d1 : op_n;/' sdram_ctrl 'tRAS bank .*auto-precharge'
	plant "the second word captured"  $C "s/if (3'(i) < op_n) begin/if (3'(i) < op_cmds) begin/" sdram_ctrl 'read|rd_last|word'
	plant "no refresh at all" rtl/mem/sdram_arbiter.sv 's/if (ref_forced) /if (1'"'"'b0) /;s/wire ref_wanted = .*/wire ref_wanted = 1'"'"'b0;/' \
		arbiter_pcxt_egatext 'REFRESH for|refresh interval|refresh debt'
fi
[ $f = 0 ] && echo "PASSED: pcxt_sdram $what" || { echo "FAILED: pcxt_sdram $what"; exit 1; }
