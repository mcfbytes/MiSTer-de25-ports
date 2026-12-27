#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as NeoGeo_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists (ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate and the clock mux.
#   verilator   the whole design: an error, an implicit net, a module-port width or a missing pin on a net is a failure
#   slang       neogeo.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro
# usage: tb/de25/neogeo_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_top
mkdir -p "$O"; O=$(cd "$O" && pwd); W=$PWD
T="rtl/cpu/T80/T80_Pack.vhd rtl/cpu/T80/T80_MCode.vhd rtl/cpu/T80/T80_ALU.vhd rtl/cpu/T80/T80_Reg.vhd rtl/cpu/T80/T80.vhd de25/rtl/t80pa_a5.vhd"
# shellcheck disable=SC2046
(cd "$O" && ghdl synth --std=08 -fsynopsys --out=verilog $(for f in $T; do echo "$W/$f"; done) -e T80pa > t80pa.v 2> ghdl.err &&
	ghdl synth --std=08 -fsynopsys --out=verilog "$W/rtl/cd/CEGen.vhd" -e CEGen > cegen.v 2>> ghdl.err)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL, and this core's IP: the clocks of de25/core_up and de25/vid_mhz
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/ng_stubs.sv" <<'V'
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}}, locked = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}}, locked = ~rst;
endmodule
module ng_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
V
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('NeoGeo_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL neogeo_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
print('neogeo_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# the fx68k's struct packed, for Verilator alone (neogeo_sys.sh)
sed 's/typedef struct {/typedef struct packed {/' rtl/cpu/FX68K/fx68k.sv > "$O/fx68k_v.sv"
sed "s#^rtl/cpu/FX68K/fx68k.sv\$#$O/fx68k_v.sv#" "$O/files" > "$O/files_v"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	"$O/ng_stubs.sv" $(cat "$O/files_v") "$O/t80pa.v" "$O/cegen.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
# fx68k writes one struct from always_ff and always_comb, as upstream and the released Minimig port do
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP):' "$O/lint.log" | grep -v 'fx68k_v.sv.*MULTIDRIVEN\|MULTIDRIVEN.*fx68k_v.sv' || true)
core=$(grep -E '^%Warning' "$O/lint.log" | grep -E ': (neogeo\.sv|rtl/|de25/rtl/)' || true)
echo "verilator: $(grep -c '^%Warning' "$O/lint.log" || true) warnings, $(grep -c '^%Error' "$O/lint.log" || true) errors; in the core's Verilog:"
echo "$core" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c
grep -q 'hps_subsys_bfm\|%Warning' "$O/lint.log" || { echo "FAIL neogeo_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL neogeo_top verilator:"; echo "$bad" | head -30; fail=1; }
sl() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 $1 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/files") $O/ng_stubs.sv $O/fw_stubs.sv $O/t80pa.v $O/cegen.v" > "$O/$2" 2>&1 || true
}
sl "" slang_decl.log
bad=$(grep -E '^(neogeo\.sv|rtl/|de25/rtl/).*: ERROR' "$O/slang_decl.log" || true)
[ "$(wc -l < "$O/slang_decl.log")" -gt 3 ] || { echo "FAIL neogeo_top: slang did not run"; fail=1; }
[ -z "$bad" ] || { echo "FAIL neogeo_top slang, declarations:"; echo "$bad" | head -${NG_SHOW:-10}; fail=1; }
sl --allow-use-before-declare slang.log
grep -q 'ERROR' "$O/slang.log" && { echo "FAIL neogeo_top slang:"; grep -A2 ERROR "$O/slang.log" | head -40; fail=1; }
echo "slang: $(grep -c 'Warning' "$O/slang.log" || true) warnings"
[ $fail = 0 ] && echo "neogeo_top: PASS" || { echo "neogeo_top: FAIL"; exit 1; }
