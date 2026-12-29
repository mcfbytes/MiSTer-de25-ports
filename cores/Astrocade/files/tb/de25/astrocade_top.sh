#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Astrocade_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists (astrocade_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, implicit net or net with two drivers, and an undriven net, latch, loop or
#               width truncation in the core's own Verilog, is a failure (but for scale and ar used as
#               truth values, and hps_io's three wider outputs)
#   ghdl        a signal of the core's VHDL that is read and never assigned is a failure
#   slang       emu read as IEEE 1800: any error is a failure, but for the use before declaration of the names in ALLOW,
#               framework text; so is an input that the core leaves open, but
#               for hps_io's unused ones, by name: they read 0, as on the DE10
#   yosys       emu elaborated and `check`ed over all its instances, the VHDL netlist too: 0 undriven or conflicting nets
# F: six planted faults, each a changed copy of Astrocade.sv: four that slang and yosys, two that verilator must refuse; the clean text runs first
# usage: tb/de25/astrocade_top.sh [F]   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/astrocade_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/astrocade_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Astrocade_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL astrocade_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
print('astrocade_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
vl() { # NAME TOP_FILE: verilator; the core's warnings in $O/NAME.core, findings in $O/NAME.vbad
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
		tb/de25/astrocade_stubs.sv $(sed "s#^Astrocade\.sv\$#$2#" "$O/files") "$O/core.v" "$O/ascal.v" 2>&1 | sed "s#$2#Astrocade.sv#g" > "$O/$1.lint.log" || true
	grep -E '^%Warning' "$O/$1.lint.log" | grep -E ': (Astrocade\.sv|rtl/|de25/rtl/)' > "$O/$1.core" || true
	{	grep -q '^%Warning' "$O/$1.lint.log" || echo "verilator said nothing: $(tail -1 "$O/$1.lint.log")"
		grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/$1.lint.log" || true
		grep -E '^%Warning-(UNDRIVEN|LATCH|UNOPTFLAT|WIDTHTRUNC)' "$O/$1.core" |
			grep -vE "WIDTHTRUNC: Astrocade\.sv:.*: Logical operator (LOGNOT|LOGOR|COND) expects 1 bit .* VARREF '(scale|ar)' generates" || true
		# a net narrower than the output that drives it is a WIDTHEXPAND: hps_io's three wider outputs, cut as in the DE10 text
		grep -E "^%Warning-WIDTHEXPAND: .*: Output port connection" "$O/$1.core" |
			grep -vE "Astrocade\.sv:.* '(ioctl_addr|ioctl_index|status)' expects" || true
	} > "$O/$1.vbad"
	[ ! -s "$O/$1.vbad" ]
}
fail=0
vl emu Astrocade.sv || { echo "FAIL astrocade_top verilator:"; head -40 "$O/emu.vbad"; fail=1; }
echo "verilator: $(grep -c '^%Warning' "$O/emu.lint.log" || true) warnings, $(grep -c '^%Error' "$O/emu.lint.log" || true) errors; in the core's Verilog:"
sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' "$O/emu.core" | sort | uniq -c
bad=$(grep -E 'never assigned|no assignment' "$O/bally.v.err" "$O/dpram.v.err" || true)
[ -z "$bad" ] || { echo "FAIL astrocade_top ghdl:"; echo "$bad" | head -20; fail=1; }

# framework text (152b982, upstream's own order) that names a net or parameter above its declaration: file and identifiers
cat > "$O/allow" <<'EOF'
sys/hps_io.sv AW DW VD byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int vid_pix vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi
sys/gamma_corr.sv gamma gamma_index
sys/hq2x.sv AWIDTH DWIDTH nextpatt
sys/scandoubler.v DWIDTH hbo
sys/video_mixer.sv DWIDTH
EOF
# hps_io's inputs for what the core has not: rumble, PS/2 output, disks, uploads, info, status writes
open='joystick_[0-5]_(rumble|ffb)|ps2_kbd_(clk_in|data_in|led_status|led_use)|ps2_mouse_(clk|data)_in|video_rotated|new_vmode|status_(in|set)|info|info_req|sd_(lba|blk_cnt|rd|wr|buff_din)|ioctl_(upload_req|upload_index|din|wait)'
# yosys reads neither GHDL's escaped names with brackets nor video_freak's mix of = and <= on hinteger: both changed in
# a copy for the driver check only, no net gains or loses a driver by it
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
t = open(O + '/core.v').read()
open(O + '/core_y.v', 'w').write(re.sub(r'\\(\S+) ', lambda m: 'e_' + re.sub(r'\W', '_', m.group(1)) + ' ', t))
v = open('sys/video_freak.sv').read()
assert v.count('hinteger  <= mul_res') == 1
open(O + '/video_freak_y.sv', 'w').write(v.replace('hinteger  <= mul_res', 'hinteger   = mul_res'))
PYEOF
SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
emu() { # NAME TOP_FILE: slang, then the driver check; findings in $O/NAME.bad
	F=$(sed "s#^Astrocade\.sv\$#$2#" "$O/files" | tr '\n' ' ')
	yosys -m slang -p "read_slang --ast-compilation-only $SL $F tb/de25/astrocade_stubs.sv $O/core.v" > "$O/$1.slang.log" 2>&1 || true
	F=$(echo "$F" | sed "s#sys/video_freak\.sv#$O/video_freak_y.sv#")
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $SL $F tb/de25/astrocade_stubs.sv $O/core_y.v; hierarchy; proc; check" \
		> "$O/$1.yosys.log" 2>&1 || true
	{	awk 'NR == FNR { for (i = 2; i <= NF; i++) ok[$1 " " $i] = 1; next }
			/: ERROR: identifier .* used before its declaration/ { split($0, q, "\047"); f = $1; sub(/:.*/, "", f); if ((f " " q[2]) in ok) next }
			/: ERROR: / { print }' "$O/allow" "$O/$1.slang.log"
		grep "${2##*/}:.*input port .* has no connection" "$O/$1.slang.log" | grep -vE ":$(grep -n '^hps_io #(' "$2" | cut -d: -f1): .* '($open)' " || true
		grep -qE '^Build (succeeded|failed)' "$O/$1.slang.log" || echo "slang did not run: $(tail -1 "$O/$1.slang.log")"
		grep -E ' ERROR: |used but has no driver|conflicting drivers' "$O/$1.yosys.log" || true
		grep -q '^Found and reported [0-9]* problems' "$O/$1.yosys.log" || echo "yosys did not reach its check: $(tail -1 "$O/$1.yosys.log")"
		sed -n '/^Found and reported [1-9]/p' "$O/$1.yosys.log"
	} > "$O/$1.bad"
	[ ! -s "$O/$1.bad" ]
}
emu emu Astrocade.sv && echo "slang and yosys: emu has 0 undriven or conflicting nets, no open input, no error of the core's" ||
	{ echo "FAIL astrocade_top slang or yosys:"; head -20 "$O/emu.bad"; fail=1; }
if [ "${1:-}" = F ]; then
	plant() { # CHECK FINDINGS_SUFFIX NAME WHAT_MUST_BE_REPORTED SED
		ck=$1 sf=$2; shift 2
		sed "$3" Astrocade.sv > "$O/$1.sv"
		cmp -s Astrocade.sv "$O/$1.sv" && { echo "FAIL planted $1: the text did not change"; fail=1; return; }
		if $ck "$1" "$O/$1.sv" || ! grep -q "$2" "$O/$1.$sf"; then echo "FAIL planted $1 was not seen"; fail=1
		else echo "planted $1: seen ($(grep -m1 "$2" "$O/$1.$sf" | sed "s#$O/##"))"; fi
	}
	plant emu bad undriven 'scale .*has no driver' 's/^assign scale = .*//'
	plant emu bad two_drivers 'conflicting drivers for emu.*hs' 's/^assign AUDIO_S .*/&\nassign hs = vga_de;/'
	plant emu bad open_input "I_CAS_DATA' has no connection" 's/^\t\.I_CAS_DATA .*//'
	plant emu bad late "'late' used before" 's/^assign AUDIO_S .*/assign AUDIO_S = late;\nwire late = 0;/'
	plant vl vbad narrow "Output port connection 'O_CAS_ADDR'" 's/^wire \[12:0\] cart_addr;/wire [11:0] cart_addr;/'
	plant vl vbad truncated 'WIDTHTRUNC.*ASSIGNW' 's/^assign AUDIO_S .*/assign AUDIO_S = audio_out[1:0];/'
fi
[ $fail = 0 ] && echo "astrocade_top: PASS" || { echo "astrocade_top: FAIL"; exit 1; }
