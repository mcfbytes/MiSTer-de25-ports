#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as CoCo3_DE25.qsf builds it: its macros and file list (de25/tools/qfiles.py), the core's VHDL and the
# scaler as GHDL netlists, the bench's stand-ins for the HPS and the IP. No simulation is run.
#   verilator   the whole design: an error, an implicit net, two drivers or an unknown pin fails anywhere; in the core's
#               files also an undriven net, a latch, an open input, a width that does not fit (allowed: coco3_lint.allow)
#   slang       emu read as IEEE 1800: a name used before its declaration fails
#   yosys       emu with the VHDL (video_freak, the framework's, as a black box): a net without a driver or with two;
#               and once more flat, in gates, for a combinational loop
# usage: tb/de25/coco3_lint.sh [uart|F [NAME]]   uart: with MISTER_DE25_UART (de25/NOTES.md, "The serial port"); F: planted faults, or one
# env:   DE25_TB_OUT (default tb/out/de25); FAULT "FILE|SED", an edit of a scratch copy of FILE (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "coco3_lint: needs $t" >&2; exit 2; }; done
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/coco3_lint_faults; mkdir -p "$L"; bad=0
	while IFS='~' read -r n w s; do
		[ -z "${2:-}" ] || [ "$2" = "$n" ] || continue
		if FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/coco3_lint.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "$w" "$L/$n.log"; then echo "ok   $n: found, $(grep -E "$w" "$L/$n.log" | head -1 | cut -c1-120)"
		else echo "FAIL $n: failed, but without $w"; tail -4 "$L/$n.log"; bad=1; fi
	done <<'EOF'
no_declaration~IMPLICIT.*HBORDER~rtl/coco3fpga.sv|/^wire HBORDER;/d
late_use~FAIL EARLY CoCo3.sv sdram_busy~CoCo3.sv|/^wire sdram_busy;/d; $ i wire sdram_busy;
no_driver~FAIL (UNDRIVEN|NODRIVER) CoCo3.sv reset~CoCo3.sv|/^assign reset = reset_sys/d
two_assigns~FAIL (DOUBLE|MULTIDRIVEN).*digitalJoy~CoCo3.sv|s/^assign digitalJoy = .*/&\nassign digitalJoy = status[22];/
narrow_net~FAIL WIDTH.* CoCo3.sv sdram_cpu_addr~CoCo3.sv|s/^wire \[24:0\] sdram_cpu_addr;/wire [22:0] sdram_cpu_addr;/
open_input~FAIL PINMISSING CoCo3.sv cpu_soon~CoCo3.sv|/^\s*\.cpu_soon\(/d
loop~FAIL LOOP~CoCo3.sv|s/^assign reset = reset_sys/assign reset = reset \& vblank | reset_sys/
wrong_pin~PINNOTFOUND.*cpu_soonx~CoCo3.sv|s/\.cpu_soon\(/.cpu_soonx(/
lost_register~FAIL (UNDRIVEN|NODRIVER) rtl/fdc.sv~rtl/fdc.sv|s/^(\s*)DENSITY <= .*/\1;/
EOF
	[ $bad = 0 ] && echo "PASSED: coco3_lint faults" || { echo "FAILED: coco3_lint faults"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/coco3_lint
mkdir -p "$O"; O=$(cd "$O" && pwd)
F=$(sed -n 's/^set_global_assignment.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip | sed 's/^de25\/\.\.\///')
[ "$(echo "$F" | wc -l)" = 6 ] || { echo "FAILED: coco3_lint, not 6 VHDL files in de25/files_de25.qip"; exit 1; }
sh tb/de25/coco3_nl.sh "$O" de25
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# the framework's stand-ins, less its one-output core PLL; this core's PLL and a RAM block
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/pll_core.sv" <<'EOS2'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign outclk_2 = refclk & ~rst;
assign outclk_3 = refclk & ~rst;
assign locked   = ~rst;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "",
	width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
assign q_a = {width_a{clock0 ^ (^address_a) ^ (^data_a) ^ wren_a}};
assign q_b = {width_b{clock1 ^ (^address_b)}};
endmodule
EOS2
python3 -B -I - "$O" "${1:-}" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O, uart = sys.argv[1], sys.argv[2] == 'uart'
e = qfiles.parse('CoCo3_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAILED: coco3_lint, missing %s' % missing)
if 'CoCo3.sv' not in hdl or 'de25/rtl/coco3_ram_a5.sv' not in hdl: sys.exit('FAILED: coco3_lint, file list not read')
if os.environ.get('FAULT'):
    import subprocess
    f, ed = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', '-E', ed, f], capture_output=True, check=True).stdout
    if new == open(f, 'rb').read() or f not in hdl: sys.exit('FAILED: coco3_lint, the fault changes nothing')
    os.makedirs(O + '/fault', exist_ok=True)
    g = O + '/fault/' + os.path.basename(f)
    open(g, 'wb').write(new)
    hdl = [g if x == f else x for x in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
if uart and 'MISTER_DE25_UART=1' not in mac: mac.append('MISTER_DE25_UART=1')
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('coco3_lint: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
INC="-I$O -I. -Isys/de25 -Isys -Irtl"
N="COCO_ROM_CART COCO_ROM_32K COCO_ROM_8K COCO_ROM_16 coco3_Char_ROM ovo"
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v05 --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	"$O/pll_core.sv" $(cat "$O/files") $(for u in $N; do echo "$O/$u.v05"; done) "$O/ascal.v05" > "$O/lint.log" 2>&1 || true
fail=0
grep -q '^%Warning' "$O/lint.log" || { echo "FAIL verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
[ -z "$bad" ] || { echo "FAIL verilator:"; echo "$bad" | head -30; fail=1; }
yosys_run() { yosys -m slang -p "$1" 2>&1 || true; }
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv $O/pll_core.sv $(for u in $N; do printf '%s ' "$O/${u}_y.v"; done)"
yosys_run "read_slang --ast-compilation-only $SL" > "$O/slang.log"
yosys_run "read_slang --keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare $SL; hierarchy; proc; check" > "$O/yosys.log"
yosys_run "read_slang --keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare $SL; hierarchy; proc; flatten; opt_clean; techmap; check" > "$O/loops.log"
python3 -B -I tb/de25/coco3_lint_check.py "$O" ${LIST:+--list} || fail=1
[ $fail = 0 ] && echo "PASSED: coco3_lint${1:+ $1}" || { echo "FAILED: coco3_lint${1:+ $1}"; exit 1; }
