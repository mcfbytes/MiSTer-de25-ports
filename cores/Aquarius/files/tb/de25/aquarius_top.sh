#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Aquarius_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists (aquarius_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate and altera_syncram.
#   verilator   the whole design: an error, an implicit net, two drivers, a missing module or an unknown pin fails anywhere;
#               in the core's own Verilog every message but the unused ones fails, unless aquarius_top.allow has it with a reason
#   slang       emu with those netlists, read as IEEE 1800: a name used before its declaration fails, as in Quartus Prime Pro
#   yosys       emu again: every undriven and every doubly driven bit, which Verilator 5 does not name
# usage: tb/de25/aquarius_top.sh [F]   F: the planted faults of aquarius_top_faults.txt, each must be named by its check.
# Needs GHDL, Verilator 5, yosys with slang. env: DE25_TB_OUT (default tb/out/de25); FAULT_FILE and FAULT, a sed script (F sets them)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/aquarius_top_faults; mkdir -p "$L"; bad=0; n=0
	while IFS='|' read -r name file want s; do
		n=$((n + 1))
		if FAULT_FILE=$file FAULT=$s DE25_TB_OUT=$L/$name sh tb/de25/aquarius_top.sh > "$L/$name.log" 2>&1; then echo "FAIL fault $name: not found"; bad=1
		elif grep -qE "^FAIL.*$want" "$L/$name.log"; then printf 'ok   fault %s: %s\n' "$name" "$(grep -m1 -E "^FAIL.*$want" "$L/$name.log" | cut -c1-170)"
		else echo "FAIL fault $name: failed, but without $want"; grep FAIL "$L/$name.log" | head -5; bad=1; fi
	done < tb/de25/aquarius_top_faults.txt
	[ $bad = 0 ] && echo "PASS: aquarius_top F, $n planted faults named" || { echo "FAIL: aquarius_top F"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/aquarius_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/aquarius_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.vg" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.vg"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
mv "$O/core.v" "$O/core.vg"
# ram_a5.sv's unused modules instantiate it: the ports they connect, no behaviour
cat > "$O/syncram.sv" <<'EOF'
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1,
	numwords_b = 2, outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "", address_reg_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "",
	init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
assign q_a = 0;
assign q_b = 0;
endmodule
EOF
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Aquarius_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL aquarius_top: missing %s' % missing)
if os.environ.get('FAULT'):
    f = os.environ['FAULT_FILE']; os.makedirs(O + '/planted/' + os.path.dirname(f), exist_ok=True)
    old = open(f, 'rb').read()
    new = subprocess.run(['sed', os.environ['FAULT'], f], capture_output=True, check=True).stdout
    if new == old or f not in hdl: sys.exit('FAIL aquarius_top: the fault changes nothing')
    open(O + '/planted/' + f, 'wb').write(new)
    hdl[hdl.index(f)] = O + '/planted/' + f
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('aquarius_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# the netlists (.vg) are read as Verilog 2005, in which SystemVerilog's words are free as names
# shellcheck disable=SC2046
verilator --lint-only +1364-2005ext+vg --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv "$O/syncram.sv" \
	$(cat "$O/files") "$O/core.vg" "$O/ascal.vg" > "$O/lint.log" 2>&1 || true
{ echo '`begin_keywords "1364-2005"'; cat "$O/core.vg"; echo '`end_keywords'; } > "$O/vhdl_y.v"
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') tb/de25/de25_stubs.sv $O/syncram.sv $O/vhdl_y.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || true
python3 -B -I tb/de25/aquarius_top.py "$O"
