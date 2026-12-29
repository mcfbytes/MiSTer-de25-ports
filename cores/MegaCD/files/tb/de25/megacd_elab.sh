#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates the whole DE25 design without Quartus: de25_top with MegaCD_DE25.qsf's macros and every file of
# de25/de25.qip and de25/files_de25.qip; VHDL goes through GHDL's synthesis to Verilog, then Verilator lints it all.
# usage: tb/de25/megacd_elab.sh   needs GHDL 7 (7.0.0-dev used) and verilator on PATH; env DE25_TB_OUT, KEEP=1 (keep the netlists)
# Fails on any error, implicit net or procedural assignment to a net, and on an unconnected pin, a port of another width
# or a truncating assignment in the core's files that megacd_elab.allow does not name. Zero extension is not judged.
set -eu
cd "$(dirname "$0")/../.."
# GHDL 5.0.1 writes Verilog that Verilator refuses: a bare "do" as a name, and nets used before their declaration
v=$(ghdl --version 2>/dev/null | sed -n '1s/^GHDL \([0-9]*\).*/\1/p')
[ "${v:-0}" -ge 7 ] || { echo "megacd_elab: needs GHDL 7 or later on PATH, found ${v:-none}" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=${DE25_TB_OUT:-tb/out/de25}/megacd_elab; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
[ -n "${KEEP:-}" ] || trap 'rm -rf "$O"' EXIT
F="--std=08 -frelaxed -fsynopsys -Wno-hide -Wno-binding --workdir=$O"
# files KIND QIP: the paths of that kind, from the repository's root
files() { awk -v k="$1" -v d="$3" '$1 == "set_global_assignment" && $3 == k {
	f = $4; if (f == "[file") { f = $7; f = (sub("^[.][.]/", "", f)) ? f : d f }; print f }' "$2"; }
defs=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)".*/-D\1/p' MegaCD_DE25.qsf)
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"

vh=$(files VHDL_FILE de25/files_de25.qip '')
# shellcheck disable=SC2086
ghdl -a $F $vh
for e in cart mcd vdp t80pa; do
	# --latches: OBJ_MAX_LINE's when/else names all four cases of two bits, which GHDL does not see
	# shellcheck disable=SC2086
	ghdl --synth $F --latches --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" || { cat "$O/$e.err"; echo "FAIL megacd_elab: $e"; exit 1; }
done
# each netlist brings its own copy of shared units: same name, same text
python3 -I - "$O" cart mcd vdp t80pa <<'PY'
import re, sys
o, seen, out = sys.argv[1], {}, []
for e in sys.argv[2:]:
    for m in re.finditer(r'^module (\S+).*?^endmodule', open(f'{o}/{e}.v').read(), re.M | re.S):
        n, t = m.group(1), m.group(0)
        if n in seen:
            assert seen[n] == t, 'two texts of ' + n
            continue
        seen[n] = t
        if n == 'vdp':   # VHDL's port names have no case, Verilator's do: take gen.sv's spelling
            use = re.search(r'^vdp vdp\s*\((.*?)^\);', open('rtl/GEN/gen.sv').read(), re.M | re.S).group(1)
            for u in re.findall(r'^\s*\.(\w+)\(', use, re.M):
                t = re.sub(r'(?i)(?<![\w.])%s(?!\w)' % u, u, t)
        out.append(t)
open(o + '/vhdl_nl.v', 'w').write('\n'.join(out) + '\n')
PY
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; exit 1; }
# Verilog sides of the parameterised entities, and sys_top_de25's generics for the netlist of ascal
cat > "$O/wrap.sv" <<'SV'
module dpram #(parameter addr_width = 8, data_width = 8) (input clock, input [addr_width-1:0] address_a, address_b,
	input [data_width-1:0] data_a, data_b, input wren_a, wren_b, enable_a, enable_b, cs_a, cs_b,
	output [data_width-1:0] q_a, q_b);
mcd_a5_tdp #(.AW(addr_width), .DW(data_width)) r(.clk(clock), .addr_a(address_a), .d_a(data_a), .we_a(wren_a),
	.q_a(q_a), .addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b));
endmodule
module dpram_dif #(parameter addr_width_a = 8, data_width_a = 8, addr_width_b = 8, data_width_b = 8) (input clock,
	input [addr_width_a-1:0] address_a, input [addr_width_b-1:0] address_b, input [data_width_a-1:0] data_a,
	input [data_width_b-1:0] data_b, input wren_a, wren_b, enable_a, enable_b, cs_a, cs_b,
	output [data_width_a-1:0] q_a, output [data_width_b-1:0] q_b);
mcd_a5_lanes #(.NAW(addr_width_a), .NDW(data_width_a), .WAW(addr_width_b), .WDW(data_width_b)) r(.clk(clock),
	.addr_a(address_a), .d_a(data_a), .we_a(wren_a), .q_a(q_a), .addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b));
endmodule
SV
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
module mm_clkmux(input wire inclk0x, inclk1x, clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
SV
sv=$(for k in SYSTEMVERILOG_FILE VERILOG_FILE; do files $k de25/de25.qip de25/; files $k de25/files_de25.qip ''; done)
echo "$sv" | grep -q MegaCD.sv && echo "$sv" | grep -q sys_top_de25 || { echo "FAIL megacd_elab: file lists not read"; exit 1; }
# Let through below: fx68k's struct members written by several blocks (it builds in Pro), jt12's ADPCM flags (ADPCM is
# off here), audio_iir_filter's upstream style, the bench's own clock-gate model.
# shellcheck disable=SC2086
verilator --lint-only --no-timing -Wno-BLKANDNBLK -Wall -Wno-fatal --error-limit 1000 $defs -DDE25_PIX_TX_PS=5555 -I. -I"$O" -Isys/de25 -Isys \
	--top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" "$O/ip.sv" "$O/wrap.sv" "$O/vhdl_nl.v" "$O/ascal_nl.v" \
	"$O/ascal_wrap.sv" $sv > "$O/lint.log" 2>&1 || true
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|PROCASSWIRE|MULTIDRIVEN|ASSIGNIN|MODDUP|LATCH|COMBDLY|INFINITELOOP|USEBEFOREDECL|UNDRIVEN)' "$O/lint.log" |
	grep -Ev 'MULTIDRIVEN: rtl/FX68K/fx68k.sv|UNDRIVEN: rtl/GEN/jt12/jt12_top.v:[0-9:]* Signal is not driven: .adpcm|COMBDLY: rtl/GEN/audio_iir|LATCH: .*/stubs.sv' || true)
echo "megacd_elab: $(echo "$sv" | wc -l) Verilog and $(echo "$vh" | wc -l) VHDL files, $(grep -c '^%Warning' "$O/lint.log" || true) lint warnings"
if [ -n "$bad" ]; then echo "$bad" | head -${LINES_MAX:-60}; echo "FAILED megacd_elab"; exit 1; fi
python3 -I - "$O/lint.log" tb/de25/megacd_elab.allow <<'PY' || { echo "FAILED megacd_elab"; exit 1; }
import re, sys
allow, used, bad, n = {}, set(), 0, 0
for l in open(sys.argv[2]):
    if l.strip() and not l.startswith('#'):
        c, f, names, why = l.rstrip('\n').split('|', 3)
        allow.update({(c, f, x): why for x in names.split()})
for l in open(sys.argv[1], errors='replace'):
    m = re.match(r'%Warning-(PINMISSING|WIDTHTRUNC|WIDTHEXPAND): ((?:MegaCD|rtl/|de25/rtl/)[^:]*):(\d+)', l)
    if not m: continue
    kind, f, _ = m.groups(); port = re.search(r"port connection '(\w+)'", l)
    if kind == 'PINMISSING': k = ('PIN', f, re.search(r"pin: '(\w+)'", l).group(1))
    elif port: k = ('WIDTH', f, port.group(1))
    elif kind == 'WIDTHTRUNC' and 'Logical operator' not in l: k = ('WIDTH', f, '-')   # a vector as a truth value is no loss
    else: continue
    n += 1
    if k in allow: used.add(k)
    else: bad += 1; print('not in megacd_elab.allow: ' + l.strip())
for k in sorted(set(allow) - used): bad += 1; print('stale entry in megacd_elab.allow: %s|%s|%s' % k)
print('megacd_elab: %d unconnected pins and width differences in the core\'s files, %d not accepted' % (n, bad))
sys.exit(bad != 0)
PY
grep -q 'Verilator\|%Warning' "$O/lint.log" || { echo "FAILED megacd_elab: no lint output"; exit 1; }
echo "PASS megacd_elab"
