#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as PokemonMini_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a GHDL
# netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit net, a missing module, two drivers is a failure; the core's
#               warnings are counted by kind; an undriven, cut or latched one that is not explained here is a failure too
#   slang       emu read by yosys's slang front end as IEEE 1800: use before declaration, a procedural assignment to a
#               net, two drivers of a variable are errors, as in Quartus Prime Pro; then yosys's check, and 3 planted faults
# usage: tb/de25/pm_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "pm_top.sh: needs $t: DID NOT RUN" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/pm_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins, the one-output core PLL replaced by one with this core's three
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/stubs.sv"
cat >> "$O/stubs.sv" <<'EOF'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk & ~rst}};
assign locked = ~rst;
endmodule
// the vendor RAM with the parameters and ports de25/rtl/ram_a5.sv gives its single-port form; any other name is an error
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "", outdata_aclr_a = "",
	clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "", power_up_uninitialized = "",
	init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a, output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
endmodule
EOF
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('PokemonMini_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL pm_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('pm_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" \
	$(cat "$O/files") "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
CORE='(pokemon_mini\.sv|rtl/|de25/rtl/)'
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP|PINNOTFOUND)' "$O/lint.log" || true)
echo "verilator: $(grep -c '^%Warning' "$O/lint.log" || true) warnings, $(grep -c '^%Error' "$O/lint.log" || true) errors; in the core's files:"
grep -E '^%Warning' "$O/lint.log" | grep -E ": $CORE" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c
grep -q '%Warning' "$O/lint.log" || { echo "FAIL pm_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL pm_top verilator:"; echo "$bad" | head -30; fail=1; }
# in the core's own files also an undriven signal, a cut width, a latch, a range or a loop, each but those named here:
#   irq.sv bus_address_out          upstream's: nothing reads it (minx.sv, irq_address_out)
#   LOGNOT 'ar', LOGOR 'scale'      a 2-bit value tested for zero, not cut
#   ASSIGNDLY ... DIV               a blend of two bytes divided by 255 is at most 255
cat > "$O/allow" <<'EOF'
^%Warning-UNDRIVEN: rtl/irq\.sv:[0-9:]* Signal is not driven: 'bus_address_out'$
^%Warning-WIDTHTRUNC: pokemon_mini\.sv:[0-9:]* Logical operator LOGNOT .* VARREF 'ar' generates 2 bits\.$
^%Warning-WIDTHTRUNC: pokemon_mini\.sv:[0-9:]* Logical operator LOGOR .* VARREF 'scale' generates 2 bits\.$
EOF
grep -E "^%Warning-(UNDRIVEN|WIDTHTRUNC|LATCH|SELRANGE|UNOPTFLAT|COMBDLY|CASEOVERLAP|CASEX): $CORE" "$O/lint.log" | grep -vEf "$O/allow" > "$O/core.txt" || true
while IFS= read -r l; do
	case $l in *"Operator ASSIGNDLY expects 8 bits on the Assign RHS, but Assign RHS's DIV generates 16 bits.")
		n=$(echo "$l" | cut -d: -f3); sed -n "${n}p" pokemon_mini.sv | grep -qE "^ *pixel_value_(red|green|blue) .* / 16'd255;" && continue ;; esac
	echo "FAIL pm_top, the core: $l"; fail=1
done < "$O/core.txt"
sl() { # LOG SLANG-OPTIONS TOP-FILE [yosys commands]
	yosys -m slang -p "read_slang --std 1800-2017 --error-limit 0 $2 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys \
		$(sed "s#^pokemon_mini.sv\$#$3#" "$O/files" | tr '\n' ' ') $O/stubs.sv${4:-}" > "$O/$1" 2>&1 || true
	grep -q 'Executing SLANG frontend\|read_slang' "$O/$1" || { echo "FAIL pm_top: slang did not run"; tail -3 "$O/$1"; fail=1; }
}
# 1: the strict reading. The framework's own files use names before their declaration (legal in Quartus for these); the core's may not
sl slang.log --ast-compilation-only pokemon_mini.sv
bad=$(grep -E "^$CORE.*(ERROR|error)" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL pm_top slang:"; echo "$bad" | head -20; fail=1; }
# 2: without that one rule every file must pass, and yosys looks for undriven and multiply driven nets and loops
C='; proc; check'
sl check.log --allow-use-before-declare pokemon_mini.sv "$C"
#    allowed: hq2x.sv's input 'mono', left open by scandoubler.v, read only where HALF_DEPTH is 1; this core sets 0
n=$(sed -n 's/^Found and reported \([0-9]*\) problems.*/\1/p' "$O/check.log")
known=$(grep -c '^Warning: Wire video_mixer$emu.mixer.\\sd.Hq2x.mono is used but has no driver.$' "$O/check.log" || true)
[ -n "$n" ] && [ "$n" = "$known" ] && [ "$n" -le 1 ] && ! grep -q '^ERROR' "$O/check.log" ||
	{ echo "FAIL pm_top slang, check:"; grep -E 'ERROR|^Warning' "$O/check.log" | head -20; tail -3 "$O/check.log"; fail=1; }
echo "slang: $(grep -cE '(ERROR|error):' "$O/slang.log" || true) errors in the strict reading, all in sys/; yosys check: $n problem(s), $known explained"
plant() { # NAME PATTERN SED LOG OPTIONS [commands]: a fault in a copy of pokemon_mini.sv must be found as PATTERN
	sed "$3" pokemon_mini.sv > "$O/bad.sv"
	if cmp -s "$O/bad.sv" pokemon_mini.sv; then echo "FAIL fault '$1' did not apply"; fail=1; return; fi
	sl "$4" "$5" "$O/bad.sv" "${6:-}"
	if grep -qE "$2" "$O/$4"; then echo "ok   fault caught: $1"; else echo "FAIL fault '$1' not caught"; fail=1; fi
}
plant "a name before its declaration" "bad\.sv.*'late_net' used before" 's/^assign BUTTONS = 0;/assign BUTTONS = {1'"'b0"', late_net}; wire late_net = reset;/' bad1.log --ast-compilation-only
plant "an undriven net" 'late_net.*no driver' 's/^assign BUTTONS = 0;/wire late_net; assign BUTTONS = {1'"'b0"', late_net};/' bad2.log --allow-use-before-declare "$C"
plant "two drivers" 'multiple conflicting drivers for emu.*late_net' 's/^assign BUTTONS = 0;/wire late_net; assign late_net = reset; assign late_net = clk_sys; assign BUTTONS = {1'"'b0"', late_net};/' bad3.log --allow-use-before-declare "$C"
[ $fail = 0 ] && echo "PASSED: pm_top" || { echo "FAILED: pm_top"; exit 1; }
