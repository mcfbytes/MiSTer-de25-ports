#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as arcadia_DE25.qsf builds it: its macros and file list (de25/tools/qfiles.py), the VHDL as GHDL
# netlists (arcadia_vhdl.sh; ascal with the build's generics), the framework's stand-ins for the HPS, the PLLs and the
# clock gate. An error, an implicit net, a missing pin or module, or two drivers is a failure anywhere; an undriven or cut
# net, a width that does not fit, an open pin, a latch or a loop is one in arcadia.sv and de25/rtl. The
# VHDL's own nets are arcadia_vhdl.sh's part. Then slang and yosys read emu with the VHDL's netlist: Verilator reports neither
# a name used above its declaration nor a net that two assigns drive. Nothing is simulated.
# usage: tb/de25/arcadia_top.sh [F]   F: planted faults in arcadia.sv, each of which must fail (needs GHDL, Verilator 5, yosys with slang)
# env:   DE25_TB_OUT (default tb/out/de25); FAULT, a sed script for a scratch copy of arcadia.sv (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/arcadia_top_faults; mkdir -p "$L"; bad=0
	while IFS='|' read -r n w s; do
		if FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/arcadia_top.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "$w" "$L/$n.log"; then echo "ok   $n: found"
		else echo "FAIL $n: failed, but without $w"; tail -3 "$L/$n.log"; bad=1; fi
	done <<'EOF'
no_declaration|IMPLICIT.*clksys|/^wire        clksys;/d
no_driver|UNDRIVEN.*sound|s/\.sound(sound)/.sound()/
two_drivers|MULTIDRIVEN|s/^assign AUDIO_S .*/&\nreg dup; always @(posedge clksys) dup <= reset; always @(posedge CLK_50M) dup <= reset; assign AUDIO_MIX[0] = dup;/
wrong_pin|PINNOTFOUND.*pause_osdx|s/\.pause_osd(/.pause_osdx(/
open_pin|PINMISSING.*clk_sys|/^	\.clk_sys(clksys),/d
narrow_net|WIDTH.*sound|s/^wire \[7:0\] sound;/wire [6:0] sound;/
late_use|slang .*'clksys' used before its declaration|/^wire        clksys;/d; s/^\/\/ de25\/rtl\/pll\.sv:.*/wire clksys;/
two_assigns|conflicting drivers for .*VGA_SL|s/^`ifndef MISTER_DE25   \/\/ assigned above/`ifdef MISTER_DE25/
no_wait_driver|yosys .*ioctl_wait.* no driver|s/\.ioctl_wait(ioctl_wait)$/.ioctl_wait()/
cut_bus|WIDTHTRUNC.*ioctl_addr|s/\.ioctl_addr(ioctl_addr\[24:0\])/.ioctl_addr(ioctl_addr)/
EOF
	[ $bad = 0 ] && echo "arcadia_top faults: PASS" || { echo "arcadia_top faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/arcadia_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/arcadia_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('arcadia_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL arcadia_top: missing %s' % missing)
if os.environ.get('FAULT'):
    import subprocess
    new = subprocess.run(['sed', os.environ['FAULT'], 'arcadia.sv'], capture_output=True, text=True, check=True).stdout
    if new == open('arcadia.sv').read(): sys.exit('FAIL arcadia_top: the fault changes nothing')
    open(O + '/arcadia.sv', 'w').write(new)
    hdl = [O + '/arcadia.sv' if f.endswith('arcadia.sv') else f for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('arcadia_top: %d Verilog files, macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
# shellcheck disable=SC2046
verilator --lint-only +1364-2005ext+v05 --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv \
	$(cat "$O/files") "$O/arcadia_core.v05" "$O/ascal.v05" > "$O/lint.log" 2>&1 || true
fail=0
grep -q '^%Warning' "$O/lint.log" || { echo "FAIL arcadia_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
[ -z "$bad" ] || { echo "FAIL arcadia_top:"; echo "$bad" | head -30; fail=1; }
core=$(grep -E '^%Warning-(WIDTH[A-Z]*|UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING): ([^: ]*/)?(arcadia\.sv|de25/rtl/[^:]*):' "$O/lint.log" || true)
# hps_io's outputs may stay open, and these inputs of features the core has not: rumble, PS/2 back channel, disks, uploads,
# video mode requests, status write-back. They read 0. Any other open pin is a fault.
out=$(sed -n 's@//.*@@; s/=.*//; s/\[VDNUM\]//; s/[[:space:],]*$//; s/^[[:space:]]*output.*[[:space:]]//p' sys/hps_io.sv | tr '\n' '|')
core=$(echo "$core" | grep -vE "^%Warning-PINMISSING: .*missing pin: '(${out}joystick_[0-5]_(rumble|ffb)|ps2_(kbd|mouse)_(clk|data)_in|ps2_kbd_led_(status|use)|video_rotated|new_vmode|status_(in|set|menumask)|sd_(lba|blk_cnt|rd|wr|buff_din)|ioctl_(upload_req|upload_index|din))'" || true)
# upstream's VIDEO_ARX and VIDEO_ARY: (!ar) tests both bits of ar, and the rest is widened with zeros
core=$(echo "$core" | grep -vE "arcadia\.sv:.*(LOGNOT expects 1 bit on the LHS, but LHS's VARREF 'ar' generates 2 bits|Operator (COND|SUB) expects 13 bits on .*(VARREF 'ar' generates 2|CONST '12'h[034]' generates 12) bits)" || true)
# hps_io's status has 128 bits; the core uses 64, as upstream
core=$(echo "$core" | grep -vE "arcadia\.sv:.*Output port connection 'status' expects 128 bits .* VARREF 'status' generates 64 bits" || true)
[ -z "$core" ] || { echo "FAIL arcadia_top, in the core's own Verilog:"; echo "$core"; fail=1; }
# emu alone, a second time. Allowed: names of sys/hps_io.sv, framework text that the released cores build with, and `i` of
# ram_a5.sv's a5_tdp, the loop variable of its two always blocks, set before each use and no hardware
{ echo '`begin_keywords "1364-2005"'; cat "$O/arcadia_core.v05"; echo '`end_keywords'; } > "$O/arcadia_core_y.v"
SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') tb/de25/de25_stubs.sv $O/arcadia_core_y.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || true
grep -qE '^Build (succeeded|failed)' "$O/slang.log" || { echo "FAIL arcadia_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
grep -q '^Found and reported [0-9]* problems' "$O/yosys.log" || { echo "FAIL arcadia_top: yosys did not reach its check"; tail -3 "$O/yosys.log"; fail=1; }
late=$(grep ': ERROR: ' "$O/slang.log" | grep -vE "^sys/hps_io\.sv:[0-9]+: ERROR: identifier '(VD|AW|DW|fp_dout|byte_cnt|gamma_en|vid_(int|hcnt|vcnt|htime|vtime|pix|vtime_hdmi|ccnt|pixrep|de_h|de_v|fclks))' used before its declaration" || true)
[ -z "$late" ] || { echo "$late" | sed 's/^/FAIL slang /' | head -20; fail=1; }
drv=$(grep -E 'ERROR: |conflicting drivers|used but has no driver|logic loop' "$O/yosys.log" | grep -vE 'conflicting drivers for a5_tdp\$[^ ]*\.\\i \[[0-9]+\]:$' || true)
[ -z "$drv" ] || { echo "$drv" | sed 's/^/FAIL yosys /' | cut -c1-260 | head -20; fail=1; }
[ $fail = 0 ] && echo "arcadia_top: PASS" || { echo "arcadia_top: FAIL"; exit 1; }
