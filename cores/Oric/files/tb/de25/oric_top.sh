#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Oric_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL's netlist (oric_ghdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate, the RAM.
#   verilator   the whole design: an error, implicit net, missing module or port, or two clocked drivers is a failure anywhere;
#               a width that does not fit, an undriven net, open input, latch or loop is one in the core's own Verilog
#   slang       emu as IEEE 1800: use before declaration, a procedural assignment to a net
#   yosys       emu with the VHDL's netlist: undriven and multiply driven bits and loops, the VHDL's too, by module and then flat; video_freak is boxed,
#               as yosys takes no `=` and `<=` on one variable
# Findings that are allowed: oric_top.allow, each by file, name and reason; an entry that matches nothing fails.
# usage: tb/de25/oric_top.sh [F]   F: planted faults, each of which must be named (needs GHDL, Verilator 5, yosys with slang)
# env:   DE25_TB_OUT (default tb/out/de25); FAULT, a sed script for a scratch copy of Oric.sv (F sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/oric_top_faults; mkdir -p "$L"; L=$(cd "$L" && pwd)
	cat > "$L/list" <<'EOF'
no_declaration;plain;IMPLICIT.*'cas_relay';s/^wire         cas_relay;//
late_use;plain;slang Oric.sv.*'cas_relay' used before its declaration;s/^wire         cas_relay;//; s/^wire casdout;/&\nwire cas_relay;/
no_driver;plain;yosys .*pravetz_layout.*no driver;s/^assign pravetz_layout = .*//
two_drivers;plain;yosys .*onflicting .*pravetz_layout;s/^assign pravetz_layout = .*/&\nassign pravetz_layout = clk_sys;/
two_clocks;plain;MULTIDRIVEN.*emu.ioctl_downlD;s/^reg clk_pix2;/&\nalways @(posedge CLK_50M) if (locked) ioctl_downlD <= 0;/
wrong_pin;plain;PINNOTFOUND.*ioctl_indexx;s/\.ioctl_index(ioctl_index)/.ioctl_indexx(ioctl_index)/
open_pin;plain;PINMISSING.*clk_in;s/^\t\.clk_in .*//
empty_pin;plain;PINCONNECTEMPTY.*patch_active;s/^\t\.patch_active  *(cload_patch_active),/\t.patch_active(),/
narrow_net;plain;WIDTH.*cload_patch_data;s/^wire   \[7:0\] cload_patch_data;/wire [6:0] cload_patch_data;/
cut_bus;plain;WIDTH.*Oric.sv.*address;s/spram #(\.address_width(16)) ram/spram #(.address_width(15)) ram/
latch;plain;LATCH.*Oric.sv.*tape_l;s/^assign tape_in = .*/reg tape_l; always @* if (!cas_relay) tape_l = casdout; assign tape_in = tape_l;/
vhdl_open;plain;yosys .*nobody is used but has no driver;s/(~unlocked)/(nobody)/; s/^wire unlocked, reset_sys;/& wire nobody;/
adc_bus;plain;yosys .*onflicting .*ADC_BUS;s/^assign USER_OUT = .*/&\nassign ADC_BUS = {4{CLK_50M}};/
EOF
	while IFS=';' read -r n arm want s; do
		( if FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/oric_top.sh > "$L/$n.log" 2>&1; then echo "BAD  $n: passed"
		elif grep '^FAIL' "$L/$n.log" | grep -qE "$want"; then echo "ok   $n: named"
		else printf '%s\n' "BAD  $n: failed, but without $want: $(grep '^FAIL' "$L/$n.log" | head -3)$(tail -2 "$L/$n.log")"; fi > "$L/$n.res" ) &
		i=$((${i:-0}+1)); [ $((i%4)) != 0 ] || wait
	done < "$L/list"
	wait
	cat "$L"/*.res
	[ "$(cat "$L"/*.res | grep -c '^ok')" = "$(wc -l < "$L/list")" ] && echo "oric_top faults: PASS" || { echo "oric_top faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/oric_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/oric_ghdl.sh netlist "$O/core.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
python3 -B -I tb/de25/oric_top.py prepare "$O"
{ echo '`begin_keywords "1364-2005"'; cat "$O/core.v"; echo '`end_keywords'; } > "$O/core_kw.v"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Oric_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL oric_top: missing %s' % missing)
if os.environ.get('FAULT'):
    new = subprocess.run(['sed', os.environ['FAULT']], input=open('Oric.sv', newline='').read(), capture_output=True, text=True, check=True).stdout
    if new == open('Oric.sv', newline='').read(): sys.exit('FAIL oric_top: the fault changes nothing')
    os.makedirs(O + '/planted', exist_ok=True)
    open(O + '/planted/Oric.sv', 'w').write(new)
    hdl = [O + '/planted/Oric.sv' if os.path.basename(f) == 'Oric.sv' else f for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('oric_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
fail=0
elab() { # NAME, the extra define, the extra file
n=$1; X=$2; F=$3
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $X -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" \
	 $(cat "$O/files") $F "$O/core_kw.v" +1364-2005ext+v05 "$O/ascal.v05" > "$O/$n.lint.log" 2>&1 || true
grep -q '^%Warning' "$O/$n.lint.log" || { echo "FAIL oric_top $n: verilator said nothing"; tail -5 "$O/$n.lint.log"; fail=1; }
SL="--std 1800-2017 --error-limit 0 --unroll-limit 70000 --top emu $(tr '\n' ' ' < "$O/defs") $X -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $F $O/stubs.sv  $O/core_kw.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/$n.slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare $SL; hierarchy; proc; check; flatten; check" > "$O/$n.yosys.log" 2>&1 || true
python3 -B -I tb/de25/oric_top.py "$O" "$n" "${FAULT:+fault}" || fail=1
}
elab plain "" ""
[ $fail = 0 ] && echo "oric_top: PASS" || { echo "oric_top: FAIL"; exit 1; }
