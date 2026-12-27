#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as VC4000_DE25.qsf builds it: its macros and file list, the VHDL as GHDL's netlists, the
# framework's stand-ins for the HPS and the PLLs. GHDL also refuses a latch and a signal with two drivers.
# Fails on an error, an implicit net or an unknown pin anywhere, and on an undriven or doubly driven net,
# a width mismatch or an open input of vc4000.sv. vc4000_elab_check.py judges the logs and holds the allowances.
# usage: tb/de25/vc4000_elab.sh [base]  (base: without the planted faults)   (GHDL 4, verilator 5, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "vc4000_elab.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/vc4000_elab
rm -rf "$O/fault"; mkdir -p "$O/fault"; O=$(cd "$O" && pwd)   # $O itself is an include path: no vc4000.sv there
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the scaler with the build's generics, as tb/de25/top.sh makes it
[ -s "$O/ascal_nl.v" ] && [ ! sys/ascal.vhd -nt "$O/ascal_nl.v" ] || {
	ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
		-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
		-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err"
	mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"; }
# the core's VHDL in files_de25.qip's order; ram_a5.vhd's component a5_dpram is unbound and becomes ram_a5.sv's module
vhd=$(sed -n 's|^set_global_assignment -name VHDL_FILE .*qip_path) \([^ ]*\).*|de25/\1|p' de25/files_de25.qip |
	sed -e 's|^de25/\.\./||')
# --no-formal: base_pack's length assertions would become $fatal, which no Verilog-2005 reader takes
# shellcheck disable=SC2086
ghdl --synth --no-formal --std=93c -frelaxed --mb-comments -Wno-hide --out=verilog $vhd -e vc4000_core > "$O/core_nl.v" 2> "$O/core_nl.err" ||
	{ echo "FAIL ghdl: vc4000_core"; head -20 "$O/core_nl.err"; exit 1; }
# ram_a5.sv's megafunction: ports and parameters only (its two users there, a5_spram_sz and a5_dpram_difclk, are not used here)
cat > "$O/syncram_stub.sv" <<'SVEOF'
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "",
	width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
assign q_a = '0;
assign q_b = '0;
endmodule
SVEOF
one() {   # nothing, or the name of a planted fault
python3 -B -I - "$O" "$@" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
# the scaler's netlist has no parameters: a wrapper takes the instance's
s = re.sub(r'(?m)^module ascal\b', 'module ascal_nl', open(O + '/ascal_nl.v').read())
# the netlists are Verilog-2005: they have signals named int and do, which SystemVerilog reserves
def v2005(name, text): open(O + '/' + name, 'w').write('`begin_keywords "1364-2005"\n' + text + '`end_keywords\n')
v2005('ascal_nl2.v', s)
v2005('core_nl2.v', open(O + '/core_nl.v').read())
hdr = re.search(r'(?ms)^module ascal_nl\s*\((.*?)\);', s).group(1)
ports = [(d, w or '', n) for d, w, n in re.findall(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
open(O + '/ascal_wrap.sv', 'w').write(
    'module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",\n'
    '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (\n' + ',\n'.join('  %s wire %s %s' % p for p in ports) +
    ');\nascal_nl nl(' + ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports) + ');\nendmodule\n')
e = qfiles.parse('VC4000_DE25.qsf')
# planted faults in a copy of vc4000.sv: a late declaration, an undriven net, a second driver, a narrow net, an unknown net
FAULTS = {'late': ('wire        clksys;\n', '', 'wire clksys_ntsc,', 'wire clksys,clksys_ntsc,'),
          'undriven': ('assign clksys = clksys_pal;', ''),
          'double': ('assign VGA_SL = 0;', 'assign VGA_SL = 0; assign VGA_SL = 1;'),
          'narrow': ('wire [15:0] joystick_analog_0,joystick_analog_1;', 'wire [14:0] joystick_analog_0; wire [15:0] joystick_analog_1;'),
          'implicit': ('.ioctl_wait(ioctl_wait),', '.ioctl_wait(ioctl_wait_x),')}
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
defs = [x.value for x in e if x.kind == 'VERILOG_MACRO']
defs.append('DE25_PIX_TX_PS=' + re.search(r'(?m)^PIX_TX_PS=(\d+)', open('de25/ip/make-ip.sh').read()).group(1))
if len(sys.argv) > 2:
    t = open('vc4000.sv').read()
    f = FAULTS[sys.argv[2]]
    for a, b in zip(f[::2], f[1::2]):
        if a not in t: sys.exit('FAIL vc4000_elab: fault text not found: ' + a)
        t = t.replace(a, b, 1)
    open(O + '/fault/vc4000.sv', 'w').write(t)
    hdl = [O + '/fault/vc4000.sv' if h.endswith('vc4000.sv') else h for h in hdl]
bench = ['tb/de25/hps_subsys_bfm.sv', 'tb/de25/de25_stubs.sv', O + '/syncram_stub.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', O + '/core_nl2.v']
open(O + '/files.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + hdl) + '\n')
# emu alone, for the slang front end: the build's files, the netlist, the PLL's and the RAM's stand-ins
emu = [f for f in bench if 'hps_subsys' not in f and 'ascal' not in f] + hdl
open(O + '/emu.f', 'w').write(' '.join(['-D' + d for d in defs] + emu) + '\n')
print('vc4000_elab: %d Verilog files; macros %s' % (len(hdl), ' '.join(defs)))
PYEOF
L="verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY"
$L -I"$O" -I. -Isys/de25 -Isys --top-module de25_top -f "$O/files.f" > "$O/top.log" 2>&1 || :
SL="$(cat "$O/emu.f") -I$O -I. -Isys/de25 -Isys"
# as IEEE 1800 has it: use before declaration and a procedural assignment to a net are errors
yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $SL" > "$O/slang.log" 2>&1 || :
# the netlist of emu: every used bit has one driver, and there is no loop
yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --keep-hierarchy --error-limit 0 \
	--blackboxed-module video_freak --top emu $SL; proc; check" > "$O/check.log" 2>&1 || :
python3 -B -I tb/de25/vc4000_elab_check.py "$O"
}
fail=0
one || fail=1
[ "${1:-}" = base ] || for f in late:"'clksys' used before" undriven:clksys double:VGA_SL narrow:joystick_analog_0 implicit:ioctl_wait_x; do
	r=$(one "${f%%:*}") || :
	case $r in
		*"FAIL "*"${f#*:}"*) echo "ok   planted fault ${f%%:*} caught: $(echo "$r" | grep "^FAIL .*${f#*:}" | head -1 | cut -c1-140)";;
		*) echo "$r" | tail -5; echo "FAIL planted fault ${f%%:*} not caught"; fail=1;;
	esac
done
[ $fail = 0 ] && echo "vc4000_elab: PASS" || { echo "vc4000_elab: FAIL"; exit 1; }
