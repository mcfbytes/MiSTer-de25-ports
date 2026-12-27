#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Jupiter_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the T80 as
# GHDL's netlist (jupiter_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate, the RAM.
#   verilator   the whole design: an error, implicit net, missing module or port, or two clocked drivers is a failure anywhere;
#               a width that does not fit, an undriven net, open input, latch or loop is one in the core's own Verilog
#   slang       emu as IEEE 1800: use before declaration, a procedural assignment to a net
#   yosys       emu with the T80's netlist: undriven and multiply driven bits and loops, the T80's too, by module and then flat; video_freak is boxed,
#               as yosys takes no `=` and `<=` on one variable
# Findings that are allowed: jupiter_top.allow, each by file, name and reason; an entry that matches nothing fails.
# usage: tb/de25/jupiter_top.sh [F]   F: planted faults, each of which must be named (needs GHDL, Verilator 5, yosys with slang)
# env:   DE25_TB_OUT (default tb/out/de25); FAULT, a sed script for a scratch copy of FAULT_FILE (F sets both)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/jupiter_top_faults; mkdir -p "$L"; L=$(cd "$L" && pwd)
	cat > "$L/list" <<'EOF'
no_declaration;Jupiter.sv;IMPLICIT.*'reset';s/^wire        ioctl_download, reset;/wire        ioctl_download;/
late_use;rtl/ace.sv;slang rtl/ace.sv.*'cpu_addr' used before its declaration;s/^wire  \[15:0\] cpu_addr;//; s/^wire \[7:0\] rom_dout;/&wire [15:0] cpu_addr;/
no_driver;Jupiter.sv;yosys .*reset.*no driver;s/^assign reset = .*//
two_drivers;Jupiter.sv;yosys .*onflicting .*reset;s/^assign reset = .*/&\nassign reset = clk_sys;/
two_clocks;Jupiter.sv;MULTIDRIVEN.*emu.loader_en;s/^reg        loader_en;/&\nalways @(posedge CLK_50M) if (RESET) loader_en <= 0;/
wrong_pin;Jupiter.sv;PINNOTFOUND.*ioctl_indexx;s/\.ioctl_index(ioctl_index)/.ioctl_indexx(ioctl_index)/
open_pin;Jupiter.sv;PINMISSING.*clk_sys;s/^\t\.clk_sys(clk_sys),//
empty_pin;rtl/ace.sv;PINCONNECTEMPTY.*WAIT_n;s/^\t\.WAIT_n(wait_n),/\t.WAIT_n(),/
open_default;rtl/ace.sv;PINMISSING.*CEN_n;s/\.CEN_n(1'b1), //
narrow_net;rtl/ace.sv;WIDTH.*rom_dout;s/^wire \[7:0\] rom_dout;/wire [6:0] rom_dout;/
cut_bus;rtl/ace.sv;WIDTH.*address_a;s/dpram #(14) xram/dpram #(13) xram/
adc_bus;Jupiter.sv;yosys .*onflicting .*ADC_BUS;s/^assign USER_OUT = .*/&\nassign ADC_BUS = {4{CLK_50M}};/
EOF
	while IFS=';' read -r n file want s; do
		( if FAULT=$s FAULT_FILE=$file DE25_TB_OUT=$L/$n sh tb/de25/jupiter_top.sh > "$L/$n.log" 2>&1; then echo "BAD  $n: passed"
		elif grep '^FAIL' "$L/$n.log" | grep -qE "$want"; then echo "ok   $n: named"
		else echo "BAD  $n: failed, but without $want: $(grep '^FAIL' "$L/$n.log" | head -3)$(tail -2 "$L/$n.log")"; fi > "$L/$n.res" ) &
		i=$((${i:-0}+1)); [ $((i%4)) != 0 ] || wait
	done < "$L/list"
	wait
	cat "$L"/*.res
	[ "$(cat "$L"/*.res | grep -c '^ok')" = "$(wc -l < "$L/list")" ] && echo "jupiter_top faults: PASS" || { echo "jupiter_top faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/jupiter_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/jupiter_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
{ echo '`begin_keywords "1364-2005"'; cat "$O/core.v"; echo '`end_keywords'; } > "$O/core_kw.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Jupiter_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL jupiter_top: missing %s' % missing)
if os.environ.get('FAULT'):
    src = os.environ['FAULT_FILE']
    old = open(src, newline='').read()
    new = subprocess.run(['sed', os.environ['FAULT']], input=old, capture_output=True, text=True, check=True).stdout
    if new == old or src not in hdl: sys.exit('FAIL jupiter_top: the fault changes nothing')
    dst = O + '/planted/' + src
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    open(dst, 'w').write(new)
    hdl = [dst if f == src else f for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('jupiter_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
fail=0
n=plain
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv \
	tb/de25/jupiter_stubs.sv $(cat "$O/files") "$O/core_kw.v" +1364-2005ext+v05 "$O/ascal.v05" > "$O/$n.lint.log" 2>&1 || true
grep -q '^%Warning' "$O/$n.lint.log" || { echo "FAIL jupiter_top $n: verilator said nothing"; tail -5 "$O/$n.lint.log"; fail=1; }
SL="--std 1800-2017 --error-limit 0 --unroll-limit 70000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') tb/de25/de25_stubs.sv tb/de25/jupiter_stubs.sv $O/core_kw.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/$n.slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare $SL; hierarchy; proc; check; flatten; check" > "$O/$n.yosys.log" 2>&1 || true
python3 -B -I tb/de25/jupiter_top.py "$O" "$n" "${FAULT:+fault}" || fail=1
[ $fail = 0 ] && echo "jupiter_top: PASS" || { echo "jupiter_top: FAIL"; exit 1; }
