#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core, emu with the framework's hps_io, running a 68000 program of its own (st_sys_rom.py) out of an SDRAM model:
#   lock     the DE25-Nano's text and the DE10-Nano's, clk_32 by clk_32: buses, video, sound, interrupts, for ST, STE, Mega STE
#            with its cache, "STEroids", and an STE that reads and writes the floppy. The two must be the same
#   gap      the download at the mailbox's pace (GAP 5) with ioctl_wait: every word in the SDRAM, and the program runs
#   refresh  refreshes counted with every overscan border open and a CPU that only reads RAM; 128 a millisecond are needed
#   fault    planted faults, which lock and gap must see
# usage: sh tb/de25/st_sys.sh [lint|short|full]   (default full; lint only reads the three texts)   needs GHDL and Verilator 5   env: DE25_TB_OUT
# The keyboard ROM (rtl/ikbd/rom/ikbd.hex) may hold anything: both texts read the same bytes.
set -eu
cd "$(dirname "$0")/../.."
M=${1:-full}; case $M in lint|short) N=3600000 NF=35000000;; full) N=6000000 NF=50000000;; *) echo "usage: st_sys.sh [lint|short|full]"; exit 2;; esac
O=${DE25_TB_OUT:-tb/out/de25}/st_sys; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$PWD
sh tb/de25/st_vhdl.sh "$O"
{ echo '`begin_keywords "1364-2005"'; cat "$O/stvhdl.v"; echo '`end_keywords'; } > "$O/vhdl_nl.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
mkdir -p "$O/run/rtl/ikbd/rom"; cp rtl/ikbd/rom/ikbd.hex "$O/run/rtl/ikbd/rom/"; cp rtl/fx68k/*.mem "$O/run/"
for r in "plain" "st plainst" "mste mste" "floppy floppy" "hog hog" "hogm mste hog"; do set -- $r; n=$1; shift; python3 -I tb/de25/st_sys_rom.py "$O/$n.bin" "$@"; done
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('AtariST_DE25.qsf')
rd = lambda f: open(f, newline='', encoding='utf-8').read()
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
own = [f for f in hdl if f.startswith(('rtl/', 'AtariST.sv', 'hps_ext.v', 'de25/rtl/')) and f != 'de25/rtl/pll.sv']
own += ['sys/hps_io.sv', 'sys/video_freak.sv', 'sys/gamma_corr.sv', 'sys/mt32pi.sv', 'sys/math.sv']
def edit(s, a, b, n=1):
    if s.count(a) != n: sys.exit('FAIL st_sys: %d times in place of %d: %s' % (s.count(a), n, a))
    return s.replace(a, b)
def tree(name, files, edits):
    out = []
    for f in files:
        # verilator defines VERILATOR and would take upstream's simulation-only halves, which Quartus never sees
        s = rd(f).replace('`ifdef VERILATOR', '`ifdef NOT_IN_QUARTUS')
        if f.endswith('fx68k.sv'):              # one unpacked structure is assigned in both ways; packed it is the same bits
            a = s.rindex('typedef struct {', 0, s.index('} s_nanod;')); s = s[:a] + 'typedef struct packed {' + s[a+16:]
        for g, a, b in edits:
            if g == f: s = edit(s, a, b)
        p = '%s/src_%s/%s' % (O, name, f); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, 'w', newline='').write(s); out.append(p)
    open('%s/files_%s' % (O, name), 'w').write('\n'.join(out) + '\n')
sd = 'rtl/sdram.v'; mcu = 'rtl/gstmcu/gstmcu.v'; top = 'AtariST.sv'
a5 = own + ['sys/de25/de25_sdram_clk.sv']
# this simulator takes no Z from a register: the DE10-Nano's data pins become a register and its enable, at the same edges
tree('de10', [f for f in own if not f.startswith('de25/')], [
    (sd, 'inout  reg [15:0]\tsd_data,', 'inout  [15:0]\tsd_data,'), (sd, 'reg [15:0] sd_din;', 'reg [15:0] sd_din, sd_o; reg sd_e;\nassign sd_data = sd_e ? sd_o : 16\'hZZZZ;'),
    (sd, "sd_data <= 16'bZZZZZZZZZZZZZZZZ;", "sd_e <= 1'b0;"), (sd, 'if (we) sd_data <= din_latch;', "if (we) begin sd_o <= din_latch; sd_e <= 1'b1; end")])
# hps_io.sv is the framework's, and this simulator takes only its DE25 text, which declares names before their use
f = O + '/src_de10/sys/hps_io.sv'; t = rd(f); g = '`ifdef MISTER_DE25\n`ifndef MISTER_LW\nde25_needs_MISTER_LW de25_lw_guard();\n`endif\n`endif\n'
t = edit(t, g, '').replace('`ifdef MISTER_DE25', '`ifndef NOT_IN_QUARTUS').replace('`ifndef MISTER_DE25', '`ifdef NOT_IN_QUARTUS')
b = re.search(r'\n`ifdef LW_UIO_FLAGS_X\n.*?\n`endif\n', t, re.S).group(0); t = edit(t, '\n`ifdef MISTER_LW\n// LW tiers', b + '`ifdef MISTER_LW\n// LW tiers'); open(f, 'w', newline='').write(t)
tree('de25', a5, [])
# every border open: display from the left border's demo position to the horizontal sync, and from line 30 to line 307
opened = [(mcu, 'cpal & hdec == 8\'d12)', 'cpal & hdec == 8\'d2)'), (mcu, 'cpal & hdec == 8\'d16)', 'cpal & hdec == 8\'d4)'),
          (mcu, '(cpal & hdec == 8\'d96) |', '(cpal & hdec == 8\'d255) |'), (mcu, '(cpal & vdec == 62 )', '(cpal & vdec == 30 )'), (mcu, '(cpal & vdec == 262)', '(cpal & vdec == 307)')]
tree('over', a5, opened)
tree('f_nowait', a5, [(top, '.ioctl_wait(ioctl_wait),', ".ioctl_wait(1'b0),")])
tree('f_hold', a5, [(top, 'dio_download <= ioctl_download | dio_pend | (dio_hold != 0);', 'dio_download <= ioctl_download;')])
tree('f_late', a5, [(sd, "STATE_CMD_CONT + CAS_LATENCY + 2'd2", "STATE_CMD_CONT + CAS_LATENCY + 2'd3")])
tree('f_ds', a5, [(sd, 'ds_q <= ds;', "ds_q <= 2'b11;")])
tree('f_mhz', a5, [(mcu, 'assign LATCH = turbo ? latch_t : latch_s;', 'assign LATCH = latch_s;')])
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/defs', 'w').write(' '.join('-D' + m for m in mac))
PYEOF
build() { # tree, options
	n=$1; shift
	# shellcheck disable=SC2046
	verilator --cc --exe --build -j 2 -O3 --no-timing --no-assert --x-assign 0 --x-initial 0 --converge-limit 10000 -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN "$@" \
		-I"$O" -I"$T" -I"$T/rtl/ikbd/hd63701" --top-module tb --Mdir "$O/obj_$n" -o sim "$T/tb/de25/st_sys_tb.sv" $(cat "$O/files_$n") \
		"$O/vhdl_nl.v" "$T/tb/de25/st_sys.cpp" > "$O/$n.build" 2>&1 || { grep -m6 -A4 -E '%Error|error:' "$O/$n.build"; echo "st_sys: FAIL, $n does not build"; exit 1; }
}
D25="$(cat "$O/defs") -CFLAGS -DDE25"
if [ "$M" = lint ]; then
	for n in de10 de25 over; do
		D=""; [ $n = de10 ] || D=$(cat "$O/defs")
		# shellcheck disable=SC2046,SC2086
		verilator --lint-only --no-timing -Wno-fatal -Wno-lint $D -I"$O" -I"$T" -I"$T/rtl/ikbd/hd63701" --top-module tb "$T/tb/de25/st_sys_tb.sv" $(cat "$O/files_$n") \
			"$O/vhdl_nl.v" > "$O/$n.lint" 2>&1 || true
		grep -A3 '%Error' "$O/$n.lint" | head -30 || true
	done; exit 0
fi
build de10 & P=$!
# shellcheck disable=SC2086
for n in de25 over f_nowait f_hold f_late f_ds f_mhz; do build $n $D25 & P="$P $!"; [ "$n" = f_nowait ] && { for p in $P; do wait "$p"; done; P=""; }; done
for p in $P; do wait "$p"; done
run() { # log, tree, ROM, options
	l=$1; b=$2; r=$3; shift 3; (cd "$O/run" && "$O/obj_$b/sim" +ROM="$O/$r.bin" "$@" > "$O/$l.log" 2>&1) || echo "FAIL the run stopped" >> "$O/$l.log"
}
bad=0
# name, ROM, status bits (4 MB; 23 STE, 24 Mega STE), clk_32, options
LOCKS="st:st:6:$N ste:plain:8388614:$N mste:mste:16777222:$N steroids:plain:25165830:$N floppy:floppy:8388614:$NF"
P=""
for a in $LOCKS; do n=$(echo "$a" | cut -d: -f1); r=$(echo "$a" | cut -d: -f2); s=$(echo "$a" | cut -d: -f3); c=$(echo "$a" | cut -d: -f4); x=""
	[ $n = floppy ] && x=+FLOPPY=1
	for b in de10 de25; do
		# shellcheck disable=SC2086
		run "lock_${n}_$b" $b "$r" +LOCK=1 +STATUS="$s" +N="$c" +OUT="$O/lock_${n}_$b.txt" $x & P="$P $!"
	done
done
for p in $P; do wait "$p"; done
for a in $LOCKS; do n=$(echo "$a" | cut -d: -f1)
	echo "lock $n: $(sed -n 's/^ran //p' "$O/lock_${n}_de25.log")"; grep -h '^refresh' "$O/lock_${n}_de25.log" | sed "s/^/lock $n: /"
	for b in de10 de25; do grep -q '^PASS$' "$O/lock_${n}_$b.log" || { sed "s/^/lock $n $b: /" "$O/lock_${n}_$b.log" | tail -5; bad=1; }; done
	if [ "$(wc -l < "$O/lock_${n}_de10.txt")" -gt 20 ] && cmp -s "$O/lock_${n}_de10.txt" "$O/lock_${n}_de25.txt"; then echo "ok   lock $n: $(wc -l < "$O/lock_${n}_de25.txt") windows of 32768 clk_32 the same"
	else
		w=$(diff "$O/lock_${n}_de10.txt" "$O/lock_${n}_de25.txt" | sed -n 's/^< H \([0-9]*\) .*/\1/p' | head -1); echo "FAIL lock $n: the texts differ, first before clk_32 ${w:-?}"; bad=1
		if [ -n "$w" ]; then # the same two runs again, that window clock by clock
			r=$(echo "$a" | cut -d: -f2); s=$(echo "$a" | cut -d: -f3); c=$(echo "$a" | cut -d: -f4); x=""; [ $n = floppy ] && x=+FLOPPY=1
			for b in de10 de25; do run "dump_${n}_$b" $b "$r" +LOCK=1 +STATUS="$s" +N="$c" +OUT="$O/dump_${n}_$b.txt" +DUMP=$((w - 32767)) $x & done; wait
			diff "$O/dump_${n}_de10.txt" "$O/dump_${n}_de25.txt" | grep -v '^[<>] H' | head -9
		fi
	fi
done
run gap_st de25 st +GAP=5 +STATUS=6 +N=$N & run gap_steroids de25 plain +GAP=5 +STATUS=25165830 +N=$N &
run ref_ste over hog +GAP=5 +HOG=1 +STATUS=8388614 +N=$N & run ref_mste over hogm +GAP=5 +HOG=1 +STATUS=16777222 +N=$N &
run ref_steroids over hog +GAP=5 +HOG=1 +STATUS=25165830 +N=$N & wait
for l in gap_st gap_steroids ref_ste ref_mste ref_steroids; do sed "s/^/$l: /" "$O/$l.log" | grep -vE ': PASS$'; grep -q '^PASS$' "$O/$l.log" || bad=1; done
[ $bad = 0 ] || { echo "st_sys: FAIL"; exit 1; }
for f in f_nowait f_hold; do run $f $f plain +GAP=5 +STATUS=6 +N=700000 & done
for f in f_late f_ds f_mhz; do run $f $f mste +LOCK=1 +STATUS=16777222 +N=$N +OUT="$O/$f.txt" & done; wait
for f in f_nowait f_hold; do if grep -q 'wrong in the SDRAM [1-9]' "$O/$f.log"; then echo "ok   fault $f: $(grep '^download' "$O/$f.log")"; else echo "FAIL fault $f: not seen"; bad=1; fi; done
for f in f_late f_ds f_mhz; do if [ "$(wc -l < "$O/$f.txt")" -gt 20 ] && ! cmp -s "$O/$f.txt" "$O/lock_mste_de10.txt"; then echo "ok   fault $f: $(cmp "$O/$f.txt" "$O/lock_mste_de10.txt" | sed 's/.*, line/the lockstep differs from window/')"; else echo "FAIL fault $f: not seen"; bad=1; fi; done
[ $bad = 0 ] && echo "st_sys: PASS" || { echo "st_sys: FAIL"; exit 1; }
