#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates the whole DE25 design without Quartus: de25_top with MegaDrive_DE25.qsf's macros and every file of
# de25/de25.qip and de25/files_de25.qip; VHDL goes through GHDL's synthesis to Verilog, then Verilator lints it all.
# usage: tb/de25/md_elab.sh   needs ghdl >= 4, verilator and yosys with slang on PATH; env DE25_TB_OUT, KEEP=1 (keep the netlists)
# Fails on any error, implicit net, unconnected input or procedural assignment to a net. yosys then reads emu and names
# every undriven net and second driver, which Verilator does not; two planted faults must be seen.
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=${DE25_TB_OUT:-tb/out/de25}/md_elab; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
[ -n "${KEEP:-}" ] || trap 'rm -rf "$O"' EXIT
F="--std=93c -frelaxed -fexplicit -fsynopsys -Wno-hide -Wno-binding --workdir=$O"
# files KIND QIP PREFIX: the paths of that kind, from the repository's root
files() { awk -v k="$1" -v d="$3" '$1 == "set_global_assignment" && $3 == k {
	f = $4; if (f == "[file") { f = $7; f = (sub("^[.][.]/", "", f)) ? f : d f }; print f }' "$2"; }
defs=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)".*/-D\1/p' MegaDrive_DE25.qsf)
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"

vh=$(files VHDL_FILE de25/files_de25.qip '')
# shellcheck disable=SC2086
ghdl -a $F $vh
for e in svp opll cegen; do
	# shellcheck disable=SC2086
	ghdl --synth $F --latches --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" || { cat "$O/$e.err"; echo "FAIL md_elab: $e"; exit 1; }
done
# each netlist brings its own copy of shared units; VHDL's port names have no case, Verilator's do
python3 -I - "$O" <<'PY'
import re, sys
o, seen, out = sys.argv[1], {}, []
ports = {'svp': ('SVP', 'rtl/cartridge.sv', r'^SVP svp\s*\((.*?)^\);'), 'opll': ('opll', 'rtl/cartridge.sv', r'^opll fm\s*\((.*?)^\);'),
         'cegen': ('CEGen', 'rtl/audio_cond.sv', r'^CEGen fltce\s*\((.*?)^\);')}
for e in ports:
    for m in re.finditer(r'^module (\S+).*?^endmodule', open(f'{o}/{e}.v').read(), re.M | re.S):
        n, t = m.group(1), m.group(0)
        if n in seen:
            assert seen[n] == t, 'two texts of ' + n
            continue
        seen[n] = t
        if n == e:
            name, f, r = ports[e]
            use = re.search(r, open(f).read(), re.M | re.S).group(1)
            for u in re.findall(r'^\s*\.(\w+)\(', use, re.M):
                t = re.sub(r'(?i)(?<![\w.])%s(?!\w)' % u, u, t)
            t = re.sub(r'^module \S+', 'module ' + name, t)
        out.append(t)
open(o + '/vhdl_nl.v', 'w').write('\n'.join(out) + '\n')
PY
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; exit 1; }
# sys_top_de25's generics for the netlist of ascal
python3 -I - "$O" <<'PY'
import re, sys
o = sys.argv[1]
s = re.sub(r'^module ascal\b', 'module ascal_nl', open(o + '/ascal_nl.v').read(), count=1, flags=re.M)
open(o + '/ascal_nl.v', 'w').write(s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
p = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "",',
     '  DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (',
     ',\n'.join('  %s wire %s %s' % x for x in p) + ');', 'ascal_nl u(' + ', '.join('.%s(%s)' % (n, n) for _, _, n in p) + ');',
     'endmodule']
open(o + '/ascal_wrap.sv', 'w').write('\n'.join(w) + '\n')
PY
sed '/^module de25_pll_core/,/^endmodule/d; /^module de25_pll_vid/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/stubs.sv"
cat > "$O/ip.sv" <<'SV'
module de25_pll_core(input wire refclk, rst, permit_cal, output wire outclk_0, outclk_1, outclk_2, locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}}; assign locked = permit_cal & ~rst;
endmodule
module de25_pll_vid(input wire refclk, rst, output wire outclk_0, outclk_1, outclk_2, locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}}; assign locked = ~rst;
endmodule
module md_clkmux(input wire inclk0x, inclk1x, clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
SV
sv=$(for k in SYSTEMVERILOG_FILE VERILOG_FILE; do files $k de25/de25.qip de25/; files $k de25/files_de25.qip ''; done)
echo "$sv" | grep -q '^MegaDrive.sv' && echo "$sv" | grep -q sys_top_de25 || { echo "FAIL md_elab: file lists not read"; exit 1; }
# headers only on the search path, so that a module whose file no qip lists is an error
mkdir -p "$O/inc"; cp sys/*.vh sys/de25/*.vh "$O/inc/"
# shellcheck disable=SC2086
verilator --lint-only --no-timing -Wno-BLKANDNBLK -Wall -Wno-fatal --error-limit 1000 $defs -DDE25_PIX_TX_PS=5555 -I. -I"$O" -I"$O/inc" \
	--top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" "$O/ip.sv" tb/de25/md_syncram_model.sv "$O/vhdl_nl.v" "$O/ascal_nl.v" \
	"$O/ascal_wrap.sv" $sv > "$O/lint.log" 2>&1 || true
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|PROCASSWIRE|MULTIDRIVEN|ASSIGNIN|MODDUP|LATCH|COMBDLY|INFINITELOOP|USEBEFOREDECL|UNDRIVEN):?' "$O/lint.log" |
	grep -Ev 'IMPLICITSTATIC|LATCH: .*/stubs.sv|COMBDLY: rtl/audio_iir|COMBDLY: sys/iir' || true)
# an input of a core module left open (hps_io's and the shared sys/ ones are the framework's; the filter's spare
# coefficient inputs are not read with use_params, nor DE_in with DE_out open)
bad="$bad$(python3 -I - "$O" $sv <<'PY'
import re, sys
inp, src = {}, {}
for f in sys.argv[2:]:
    src[f] = re.sub(r'//[^\n]*', '', open(f, errors='replace').read())
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)endmodule', src[f], re.S):
        inp[m[1]] = set(re.findall(r'\binput\b[^,;)]*?(\w+)\s*(?=[,;)\n]|$)', m[2]))
ok = {('IIR_filter', p) for p in 'cx cx0 cx1 cx2 cy0 cy1 cy2 input_r'.split()} | {('video_cleaner', 'DE_in')}
for m in re.finditer(r"PINMISSING: (\S+?):(\d+):\d+: Instance has missing pin: '(\w+)'", open(sys.argv[1] + '/lint.log').read()):
    if m[1] not in src or m[1].startswith('sys/'): continue
    L = src[m[1]].split('\n'); k = int(m[2]) - 1
    while k >= 0 and not ((q := re.match(r'\s*(\w+)\b', L[k])) and q[1] in inp): k -= 1
    if k < 0: print('?', m[0]); continue
    if q[1] != 'hps_io' and m[3] in inp[q[1]] and (q[1], m[3]) not in ok: print('open input %s of %s at %s:%s' % (m[3], q[1], m[1], m[2]))
PY
)"
echo "md_elab: $(echo "$sv" | wc -l) Verilog and $(echo "$vh" | wc -l) VHDL files, $(grep -c '^%Warning' "$O/lint.log" || true) lint warnings"
if [ -n "$bad" ]; then echo "$bad" | head -${LINES_MAX:-60}; echo "FAILED md_elab"; exit 1; fi
grep -q 'Verilator\|%Warning' "$O/lint.log" || { echo "FAILED md_elab: no lint output"; exit 1; }
# yosys refuses video_freak's mix of = and <= on hinteger and a ramstyle in iir_filter: changed in copies, for this check only
sed 's/hinteger  <= mul_res/hinteger   = mul_res/' sys/video_freak.sv > "$O/video_freak_y.sv"
sed 's/(\* *ramstyle[^*]*\*)//' sys/iir_filter.v > "$O/iir_filter_y.v"
Y=$(echo "$sv" | sed "s#^sys/video_freak\.sv#$O/video_freak_y.sv#; s#^sys/iir_filter\.v#$O/iir_filter_y.v#" | grep -v '^MegaDrive.sv')
# 68k.v's loop variable i, which two blocks set before each use, is no hardware and is let through
drivers() { # NAME TOP: the findings in NAME.bad, true if there are none
	# shellcheck disable=SC2086
	yosys -m slang -p "read_slang --std 1800-2017 --error-limit 0 --unroll-limit 200000 --keep-hierarchy --allow-use-before-declare --top emu $(echo $defs) -DDE25_PIX_TX_PS=5555 -I. -I$O -I$O/inc $O/ip.sv $O/stubs.sv tb/de25/md_syncram_model.sv $O/vhdl_nl.v $(echo $Y) $2; hierarchy; proc; check" > "$O/$1.y.log" 2>&1 || true
	grep -q '^Found and reported [0-9]* problems' "$O/$1.y.log" || { echo "yosys did not reach its check"; tail -5 "$O/$1.y.log"; } > "$O/$1.bad"
	grep -E '^Warning: |^ *ERROR' "$O/$1.y.log" | grep -E 'multiple conflicting|is used but has no driver|ERROR' | grep -v '\.md_board\.m68k\.\\i \[' | sort -u >> "$O/$1.bad" || true
	[ ! -s "$O/$1.bad" ]
}
: > "$O/base.bad"; drivers base MegaDrive.sv || { head -40 "$O/base.bad"; echo "FAILED md_elab: drivers"; exit 1; }
sed 's/^assign PAL = status\[7\];/ /' MegaDrive.sv > "$O/f1.sv"
sed 's/^assign PAL = status\[7\];/assign PAL = status[7]; assign PAL = status[8];/' MegaDrive.sv > "$O/f2.sv"
for f in f1 f2; do
	cmp -s MegaDrive.sv "$O/$f.sv" && { echo "FAILED md_elab: fault $f is not planted"; exit 1; }
	: > "$O/$f.bad"; drivers $f "$O/$f.sv" || true
	grep -q PAL "$O/$f.bad" || { echo "FAILED md_elab: fault $f not seen"; exit 1; }
done
echo "md_elab: yosys: no undriven net and no second driver in emu, 2 planted faults seen"
echo "PASS md_elab"
