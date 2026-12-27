#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as TRS-80_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as GHDL's
# netlists, stand-ins for the HPS, the PLLs, the clock gate and the RAM block. Twice: as the project is, and with MISTER_DE25_UART.
#   verilator   any error, implicit net, missing module or port, or net with two drivers fails, and so does an undriven net,
#               latch or loop in the core's own Verilog; so does a cut or narrow connection that trs80_top.allow does not name
#   slang       the core's Verilog read as IEEE 1800: use before declaration and assignment to a net are errors, as in Quartus Pro
#   yosys       `emu` with the VHDL's netlist: every net without a driver or with two, and every loop
# usage: tb/de25/trs80_top.sh [F]   F: planted faults in TRS-80.sv, each of which must be named   (needs GHDL, Verilator 5, yosys with slang)
# env: DE25_TB_OUT (default tb/out/de25); FAULT, a sed script for a scratch copy of TRS-80.sv (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/trs80_top_faults; mkdir -p "$L"; bad=0
	while IFS='|' read -r n w s; do
		if FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/trs80_top.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -E '^FAIL|^%' "$L/$n.log" | grep -E "$w" > "$L/$n.hit"; then echo "ok   $n: $(head -1 "$L/$n.hit" | cut -c1-150)"
		else echo "FAIL $n: failed, but without $w"; tail -3 "$L/$n.log"; bad=1; fi
	done <<'EOF'
no_declaration|IMPLICIT.*midi_tx|s/^wire midi_tx, midi_rx;/wire midi_rx;/
late_use|slang .*'audiomix' used before its declaration|0,/^wire  \[8:0\] audiomix;/s///; s/^assign AUDIO_S=1 ;/&\nwire [8:0] audiomix;/
net_in_always|PROCASSWIRE.*prev_status_15|s/^logic prev_status_15 ;/wire prev_status_15 ;/
no_driver|yosys .*sd_lba.* no driver|/^assign sd_lba\[3\]=/d
two_assigns|conflicting drivers.*VGA_SCALER|s/^assign VGA_SCALER .*/assign VGA_SCALER = status[0];\nassign VGA_SCALER = status[1];/
wrong_pin|PINNOTFOUND.*overscanx|s/\.overscan(/.overscanx(/
open_pin|PINMISSING.*clk42m|/^\t\.clk42m(/d
narrow_net|WIDTH.*audiomix|s/^wire  \[8:0\] audiomix;/wire  [7:0] audiomix;/
cut_bus|WIDTHTRUNC.*joy0|s/\.joy0(joystick_0\[7:0\])/.joy0(joystick_0)/
EOF
	[ $bad = 0 ] && echo "trs80_top faults: PASS" || { echo "trs80_top faults: FAIL"; exit 1; }
	exit 0
fi
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "trs80_top: DID NOT RUN, needs $t"; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/trs80_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/trs80_ghdl.sh netlist "$O/core.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('TRS-80_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
if os.environ.get('FAULT'):
    import subprocess
    new = subprocess.run(['sed', os.environ['FAULT'], 'TRS-80.sv'], capture_output=True, text=True, check=True).stdout
    if new == open('TRS-80.sv').read(): sys.exit('FAIL trs80_top: the fault changes nothing')
    os.makedirs(O + '/f', exist_ok=True)
    open(O + '/f/TRS-80.sv', 'w').write(new)
    hdl = [O + '/f/TRS-80.sv' if f.endswith('TRS-80.sv') else f for f in hdl]
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('trs80_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
fail=0
elab() { # NAME, the extra define
n=$1; X=$2
# shellcheck disable=SC2046,SC2086
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $X -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv \
	tb/de25/trs80_stubs.sv $(cat "$O/files") "$O/core.v" "$O/ascal.v" > "$O/$n.lint.log" 2>&1 || true
grep -q '^%Warning' "$O/$n.lint.log" || { echo "FAIL trs80_top $n: verilator said nothing"; tail -5 "$O/$n.lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP)' "$O/$n.lint.log" || true)
[ -z "$bad" ] || { echo "FAIL trs80_top $n verilator:"; echo "$bad" | head -40; fail=1; }
core=$(grep -E '^%Warning-(WIDTH[A-Z]*|UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING|MULTIDRIVEN|ASCRANGE|SELRANGE|PINCONNECTEMPTY): ([^ ]*/)?(TRS-80\.sv|rtl/[^:]*|de25/rtl/[^:]*):' "$O/$n.lint.log" || true)
# an operand that Verilog widens with zeros loses nothing; every narrow port connection and every cut counts
core=$(printf '%s\n' "$core" | grep -vE '^%Warning-WIDTHEXPAND: [^ ]+ Operator [A-Z]+ expects' || true)
# hps_io's outputs may stay open, and these inputs of features the core has not: rumble, PS/2 back channel, uploads, video mode
# requests, status write-back, and save_idle (DE25 only; open means "not known" to the host). They read 0, on the DE10 too.
out=$(sed -n 's@//.*@@; s/=.*//; s/\[VDNUM\]//; s/[[:space:],]*$//; s/^[[:space:]]*output.*[[:space:]]//p' sys/hps_io.sv | tr '\n' '|')
core=$(printf '%s\n' "$core" | grep -vE "^%Warning-PINMISSING: ([^ ]*/)?TRS-80\.sv:.*missing pin: '(${out}joystick_[0-5]_(rumble|ffb)|ps2_(kbd|mouse)_(clk|data)_in|ps2_kbd_led_(status|use)|video_rotated|new_vmode|save_idle|status_(in|set)|ioctl_(upload_req|upload_index|din))'" || true)
while IFS='|' read -r f m why; do
	case $f in \#*|"") continue;; esac
	printf '%s\n' "$core" | grep -F -- "$m" | grep -qE "^%Warning-[A-Z]*: ([^ ]*/)?$f:" || { [ -n "${FAULT:-}" ] || { echo "FAIL trs80_top $n: allowance not used: $f $m"; fail=1; }; continue; }
	core=$(printf '%s\n' "$core" | awk -v f="$f:" -v m="$m" '!(index($2, f) && index($0, m))')
done < tb/de25/trs80_top.allow
[ -z "$core" ] || { echo "FAIL trs80_top $n, in the core's own Verilog:"; echo "$core" | sed "s#$O/##" | cut -c1-230; fail=1; }
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $X -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') tb/de25/de25_stubs.sv tb/de25/trs80_stubs.sv $O/core.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/$n.slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module altera_syncram $SL; hierarchy; proc; check" > "$O/$n.yosys.log" 2>&1 || true
grep -qE '^Build (succeeded|failed)' "$O/$n.slang.log" || { echo "FAIL trs80_top $n: slang did not run"; tail -3 "$O/$n.slang.log"; fail=1; }
grep -q '^Found and reported [0-9]* problems' "$O/$n.yosys.log" || { echo "FAIL trs80_top $n: yosys did not reach its check"; tail -3 "$O/$n.yosys.log"; fail=1; }
# allowed, by file and name: framework text of sys/ that the released cores build with, and `i` of ram_a5.sv's a5_tdp, the loop
# variable of its two always blocks: set before each use and no hardware
late=$(grep ': ERROR: ' "$O/$n.slang.log" | grep -vE "^sys/(hps_io\.sv:[0-9]+: ERROR: identifier '(VD|AW|DW|fp_dout|byte_cnt|gamma_en|vid_(int|hcnt|vcnt|htime|vtime|pix|vtime_hdmi|ccnt|pixrep|de_h|de_v|fclks))'|(video_mixer\.sv|scandoubler\.v|hq2x\.sv):[0-9]+: ERROR: identifier 'DWIDTH'|hq2x\.sv:[0-9]+: ERROR: identifier '(AWIDTH|nextpatt)'|scandoubler\.v:[0-9]+: ERROR: identifier 'hbo'|mt32pi\.sv:[0-9]+: ERROR: identifier 'sda_out'|gamma_corr\.sv:[0-9]+: ERROR: identifier '(gamma|gamma_index)') used before its declaration" || true)
[ -z "$late" ] || { printf '%s\n' "$late" | sed "s#$O/##; s/^/FAIL slang /" | cut -c1-230 | head -40; fail=1; }
drv=$(grep -E 'ERROR: |conflicting (drivers|with)|Drivers conflicting|used but has no driver|logic loop' "$O/$n.yosys.log" | grep -vE 'conflicting drivers for a5_tdp\$[^ ]*\.\\i \[[0-9]+\]:$' || true)
[ -z "$drv" ] || { printf '%s\n' "$drv" | sed 's/^/FAIL yosys /' | cut -c1-230 | head -40; fail=1; }
}
elab plain ""
elab uart -DMISTER_DE25_UART=1
[ $fail = 0 ] && echo "trs80_top: PASS" || { echo "trs80_top: FAIL"; exit 1; }
