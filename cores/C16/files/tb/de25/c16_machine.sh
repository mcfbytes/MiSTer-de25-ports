#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine, C16.sv included, in lockstep: upstream's text against the DE25's (tb/de25/c16_machine_tb.sv) on random
# 6502 programs of our own in the machine and in both drives (tb/de25/c16_prog.py). Picture, sound, bus, disk traffic, tape
# and serial bus as hashes; the LED by its count of clocks. Alike in both builds, so not compared here: the VHDL (GHDL netlists of the DE25's), the RAM and
# ROM entities, the PLLs, sys/. Upstream's text needs a few declarations changed for Verilator, counted below.
# usage: tb/de25/c16_machine.sh [MCLK [SEED...]]   MCLK: millions of clocks a run (default 12)   needs ghdl, Verilator 5
#        tb/de25/c16_machine.sh F [MCLK]           planted faults in the DE25's text
#        tb/de25/c16_machine.sh E [MCLK [SEED...]] a short tape that ends: the player stops one clock later here (de25/NOTES.md,
#                                                  "The Verilog"), so sound and tape are not compared: picture, bus and disks are
# env: DE25_TB_OUT (default tb/out/de25); TRACE="+from=N +to=M": a window clock by clock, the first differences
# are printed; TRACE="+tape=N": a tape of N bytes, which ends within a run (default 12000)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator python3; do command -v $t >/dev/null || { echo "c16_machine.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/c16_machine; mkdir -p "$O/inc"; O=$(cd "$O" && pwd)
F=; E=; if [ "${1:-}" = F ]; then F=1; shift; elif [ "${1:-}" = E ]; then E=1; TRACE="+tape=400 ${TRACE:-}"; shift; fi
M=${1:-12}; [ $# -eq 0 ] || shift
sh tb/de25/c16_vhdl.sh "$O" netlist > "$O/ghdl.log" 2>&1 || { tail -5 "$O/ghdl.log"; echo "FAILED: c16_machine, GHDL"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/inc/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
O = sys.argv[1]
def rd(f): return open(f, encoding='latin-1', newline='').read()
def wr(f, t):
    os.makedirs(os.path.dirname(f), exist_ok=True); open(f, 'w', encoding='latin-1', newline='').write(t)
def sub(t, a, b, n):
    t, k = re.subn(a, b, t, flags=re.M)
    if k != n: sys.exit('FAIL c16_machine: %d of %r, %d expected' % (k, a, n))
    return t
nl, seen = '', set()
for e in ('c1530', 't65', 'iecdrv_via6522'):
    t = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', rd('%s/%s.v' % (O, e)))
    for m in re.finditer(r'^module (\S+)(.*?)^endmodule', t, re.M | re.S):
        if m.group(1) not in seen: seen.add(m.group(1)); nl += m.group(0) + '\n'
    if e == 't65':                                                      # its names as this GHDL spells them
        m = re.search(r'^module (t65)\s*\((.*?)\);', t, re.M | re.S | re.I); cpu = m.group(1)
        pin = {p.lower(): p for p in re.findall(r'(?:input|output)\s+(?:\[[^\]]+\])?\s*(\w+)', m.group(2))}
wr(O + '/vhdl.v05', nl)
sys_ = ['sys/' + f for f in ('video_freak.sv', 'math.sv', 'video_mixer.sv', 'video_freezer.sv', 'gamma_corr.sv', 'scandoubler.v', 'hq2x.sv')]
# in upstream's build with its own text: framework fix C7 changes the DE25's
clean = ['sys/video_cleaner.sv']
sid = ['rtl/sid/sid_%s.sv' % x for x in ('dac', 'envelope', 'filter', 'tables', 'voice', 'top')]
core = ['rtl/iec_drive/c1541_%s.sv' % x for x in ('multi', 'drv', 'gcr', 'direct_gcr', 'track', 'logic')] + ['rtl/' + f + '.v' for f in
       ('mos8501', 'mos6529', 'colors_to_rgb', 'c16_keymatrix', 'ted', 'sid_card', 'c16')] + ['C16.sv']
wr(O + '/on.v', '`define MISTER_DE25 1\n'); wr(O + '/off.v', '`undef MISTER_DE25\n')
wr(O + '/a5_tdp.sv', re.search(r'^module a5_tdp.*?^endmodule', rd('de25/rtl/ram_a5.sv'), re.M | re.S).group(0) + '\n')
for v in ('up', 'a5'):
    out = []
    for f in sid + core:
        t = rd(f)
        if f in ('rtl/mos8501.v', 'rtl/iec_drive/c1541_logic.sv'):      # T65's pins as the netlist has them
            a = t.index('T65 cpu'); b = t.index('\n);', a)
            i = re.sub(r'(?m)^(\s*\.)(\w+)', lambda m: m.group(1) + pin[m.group(2).lower()], t[a:b]).replace('T65', cpu, 1).replace('.do(', '.\\do (')
            if v == 'up': i = sub(i, r'\(\r?\n', "(\n." + pin['bcd_en'] + "(1'b1),   // the entity's default\n", 1)
            t = t[:a] + i + t[b:]
        if v == 'up':                                                   # nets assigned in always blocks, `wire` arguments
            if f.endswith('sid_top.sv'):
                t = sub(t, r'^wire( *\[7:0\] *(?:_st_out|p_t_out|ps__out|pst_out)\[N\*3\];)', r'reg \1', 4)
                t = sub(t, r'bus_data\[i\] = ', 'bus_data[i] <= ', 4)
            if f.endswith(('sid_filter.sv', 'sid_tables.sv')):
                t = sub(t, r'^(function.*)\(wire ', r'\1(input ', 3); t = re.sub(r'^(function.*), wire ', r'\1, input ', t, flags=re.M)
            if f.endswith('c1541_gcr.sv'): t = sub(t, r'^wire( \[3:0\] nibble_out;)', r'reg \1', 1)
            if f.endswith('c1541_multi.sv'): t = sub(t, r'^(\toutput)(  \[7:0\] par_data_o,)', r'\1 reg\2', 1)
        wr('%s/%s/%s' % (O, v, f), t); out.append('%s/%s/%s' % (O, v, f))
    own = ['rtl/iec_drive/iecdrv_misc.sv', 'rtl/ddram.sv'] if v == 'up' else ['de25/rtl/iecdrv_misc_a5.sv', 'de25/rtl/ddram_a5.sv', O + '/a5_tdp.sv', 'de25/rtl/snes_fifo_a5.sv']
    if v == 'up': own.insert(0, 'de25/rtl/snes_fifo_a5.sv')             # the tape player's netlist uses it in both
    wr('%s/%s.f' % (O, v), '\n'.join([O + '/on.v'] + sys_ + ([O + '/off.v'] if v == 'up' else []) + clean + own + out + [O + '/vhdl.v05', 'tb/de25/c16_machine_tb.sv']) + '\n')
PYEOF
build() { # NAME FILELIST
	# shellcheck disable=SC2046
	verilator --binary --timing -O3 -j 2 +1364-2005ext+v05 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN $([ "$2" = up ] || echo -DMISTER_DE25=1) -I"$O/inc" -I. -Isys --top-module tb \
		-GMCLK="$M" --Mdir "$O/$1.d" -o t $(cat "$O/${3:-$2}.f") > "$O/$1.build" 2>&1 || { grep -m12 -A3 '%Error' "$O/$1.build" || tail -12 "$O/$1.build"; echo "FAILED: c16_machine, $1 does not build"; exit 1; }
}
run() { # NAME SEED
	(cd "$O/s$2" && "$O/$1.d/t" "+verilator+seed+$2" "+seed=$2" ${TRACE:-} > "$1.all"; grep '^T' "$1.all" > "$1.trace"; grep -E '^[0-9]+ video|^work' "$1.all" > "$1.log"; grep -E '^(lamp|loaded)' "$1.all" > "$1.cnt") || :
}
cmp2() { # equal hashes, enough work, and the two counted signals within 64 clocks
	if [ -n "$E" ]; then for v in up "$1"; do awk '/video/ { print $1, $3, $7, $9 }' "$O/s$2/$v.log" > "$O/s$2/$v.vbd"; done; cmp -s "$O/s$2/up.vbd" "$O/s$2/$1.vbd"
	else cmp -s "$O/s$2/up.log" "$O/s$2/$1.log"; fi && grep -q '^work enough' "$O/s$2/$1.log" &&
		paste "$O/s$2/up.cnt" "$O/s$2/$1.cnt" | awk '{ d = $2 - $4; if (d < -64 || d > 64) bad = 1; n++ } END { exit bad || n != 2 }'
}
fail=0
build up up & p=$!; build a5 a5; wait $p
[ -z "$F" ] || set -- 1     # the faults run on program 1
for s in ${*:-1 2 4}; do
	mkdir -p "$O/s$s"; python3 -I tb/de25/c16_prog.py "$O/s$s" "$s"      # once, before both runs read it
	run up "$s" & p=$!; run a5 "$s"; wait $p
	if cmp2 a5 "$s"; then echo "ok   program $s: $(grep -c video "$O/s$s/a5.log") hashes equal; $(sed -n 's/^work: //p' "$O/s$s/a5.log"); LED and tape loaded, clocks: $(paste "$O/s$s/up.cnt" "$O/s$s/a5.cnt" | awk '{ printf "%s/%s ", $2, $4 }')"
	else echo "FAIL program $s, columns that differ (first at): $(paste -d' ' "$O/s$s/up.log" "$O/s$s/a5.log" | awk '/video/ { for (i = 3; i <= 11; i += 2) if ($i != $(i + 11) && !f[i]++) printf "%s %s, ", $(i - 1), $1 }')"; diff "$O/s$s/up.log" "$O/s$s/a5.log" | head -4 | cut -c1-200; diff "$O/s$s/up.trace" "$O/s$s/a5.trace" | cut -c1-200 | head -${TRACE_LINES:-40}; grep '^work' "$O/s$s/a5.log" || :; fail=1; fi
done
one_fault() { # NAME FILE EDIT
	mkdir -p "$O/$1/$(dirname "$2")"; sed "$3" "$O/a5/$2" > "$O/$1/$2"
	if cmp -s "$O/$1/$2" "$O/a5/$2"; then echo "FAIL fault $1: the edit matched nothing"; return; fi
	sed "s#^$O/a5/$2\$#$O/$1/$2#" "$O/a5.f" > "$O/$1.f"; build "$1" "$1"; run "$1" 1
	if [ "$(grep -c video "$O/s1/$1.log")" != "$(grep -c video "$O/s1/up.log")" ]; then echo "FAIL fault $1: did not run to its end"
	elif cmp -s "$O/s1/up.log" "$O/s1/$1.log"; then echo "FAIL fault $1: not caught"
	else echo "ok   fault $1: caught at $(diff "$O/s1/up.log" "$O/s1/$1.log" | sed -n '2s/^< \([0-9]*\).*/\1/p') clocks"; fi
}
if [ -n "$F" ]; then
	rm -f "$O"/fault.*                             # all at once: each has its own build
	while IFS='|' read -r n file edit; do (one_fault "$n" "$file" "$edit") > "$O/fault.$n" 2>&1 & done <<'EOF'
drive_clock|C16.sv|s/3546896 : 3579545/3546890 : 3579545/
kernal_page|C16.sv|s/^assign kern = (c16_addr\[15:8\]==8'hFC);/assign kern = (c16_addr[15:8]==8'hFB);/
bank_register|C16.sv|s/{romh,roml} <= c16_addr\[3:0\]/{romh,roml} <= {c16_addr[1:0],c16_addr[3:2]}/
drive_bus|C16.sv|s/\.iec_clk_i(c16_iec_clk_o & ext_iec_clk)/.iec_clk_i(ext_iec_clk)/
ted_irq_bits|rtl/ted.v|s/^localparam LPIrq=1'b1/localparam LPIrq=1'b0/
open_bus|rtl/c16.v|s/8'hFD, 3'b111};/8'hFD, 3'b110};/
EOF
	wait; cat "$O"/fault.*
	[ "$(cat "$O"/fault.* | grep -c '^ok   fault .* caught at [0-9]')" = 6 ] || fail=1
fi
[ $fail = 0 ] && echo "PASSED: c16_machine" || { echo "FAILED: c16_machine"; exit 1; }
