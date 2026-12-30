#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as MadMotor_DE25.qsf builds it.
# usage: tb/de25/madmotor_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/madmotor_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the sound CPU's VHDL as a netlist 
VH=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \.\.\/\([^ ]*\) *\].*/\1/p' de25/files_de25.qip)
mkdir -p "$O/vhdl"
# GHDL takes "when others => null" for a latch where the eight values above it are the whole case: the copy ends these two cases on the last one
ALU=rtl/audio/huc6280/HUC6280_ALU.vhd
awk '/when "111" =>.*INC/ || /when "101" =>.*TRB,TSB/ && !t++ {sub(/when "1.1" =>/, "when others =>"); n++} /when others => null;/ && ++k < 3 {next} {print}' \
	"$ALU" > "$O/vhdl/HUC6280_ALU.vhd"
VH=$(echo "$VH" | sed "s|$ALU|$O/vhdl/HUC6280_ALU.vhd|")
# shellcheck disable=SC2086
ghdl -a --std=08 -fsynopsys -fexplicit --workdir="$O/vhdl" $VH 2> "$O/vhdl.err" || { cat "$O/vhdl.err"; echo "FAIL madmotor_top: VHDL"; exit 1; }
ghdl --synth --std=08 -fsynopsys -fexplicit --syn-binding --workdir="$O/vhdl" --out=verilog HUC6280 > "$O/huc.v" 2> "$O/huc.err" || { grep error "$O/huc.err"; exit 1; }
grep -q '^module huc6280_ag' "$O/huc.v" || { echo "FAIL madmotor_top: the CPU's netlist is not whole"; exit 1; }
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('MadMotor_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL madmotor_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open('de25/files_de25.qip').read(), re.M)
open(O + '/inc', 'w').write(''.join('-I%s\n' % os.path.normpath('de25/' + d) for d in inc))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('madmotor_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
fail=0
# NAME FILELIST: emu read in full by the same front end, then yosys's own driver check into NAME.log. video_freak and video_scale_int, the
# framework's, mixes the two kinds of assignment in one block, which this front end does not take: black boxes here, like the sound CPU, whose netlist it cannot hold
drive() {
	sed "s|^[^/]|$PWD/&|" "$2" > "$O/$1.abs"
	(cd "$O" && yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 --ignore-timing --ignore-initial --blackboxed-module video_freak --blackboxed-module video_scale_int --blackboxed-module HUC6280 \
		--error-limit 0 --top emu $(tr '\n' ' ' < defs) -I$O -I$OLDPWD -I$OLDPWD/sys/de25 -I$OLDPWD/sys $(sed "s|^-I|&$OLDPWD/|" inc | tr '\n' ' ') \
		$(tr '\n' ' ' < "$1.abs") $OLDPWD/tb/de25/madmotor_stubs.sv huc.v; proc; check; opt_clean") > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: verilator over the whole design into NAME.log
vlint() {
	# shellcheck disable=SC2046
	verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		-UVERILATOR $(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys $(cat "$O/inc") --top-module de25_top tb/de25/hps_subsys_bfm.sv \
		"$O/fw_stubs.sv" tb/de25/madmotor_stubs.sv "$O/huc.v" $(cat "$2") "$O/ascal.v" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: slang over emu into NAME.log
slang() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/madmotor_stubs.sv $O/huc.v" > "$O/$1.log" 2>&1 || true
}
CORE='(MadMotor\.sv|rtl/|donors/|de25/rtl/|ctl/)'
SL="^$CORE.*(ERROR|error:)"
WARN="^%Warning-((UNDRIVEN|LATCH|PINMISSING): $CORE|WIDTH[A-Z]*: de25/rtl/)"
vlint lint "$O/files"
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" | grep -v 'MULTIDRIVEN.*: sys/de25/de25_rst_sync' | \
	grep -v "MULTIDRIVEN: rtl/fx68k/fx68k.sv.*regs68[LH]'" || true)      # its second block is an initial for simulation only
# a missing pin counts when it is an input of the core's own module, or one of hps_io's that this core uses
own=$(grep -E "$WARN" "$O/lint.log" | grep -v PINMISSING || true)
cat > "$O/pins.py" <<'PYEOF'
import re, sys
files = open(sys.argv[2]).read().split()
inputs = {}
for f in files:
    x = re.sub(r'//[^\n]*|/\*.*?\*/', '', open(f, encoding='latin-1').read(), flags=re.S)
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)\bendmodule\b', x, re.S):
        names = set()
        for d in re.finditer(r'\binput\b([^;)]*?)(?=\b(?:input|output|inout)\b|[;)])', m.group(2)):
            names |= set(re.findall(r'(\w+)\s*(?=,|$)', re.sub(r'\[[^\]]*\]', ' ', d.group(1).strip())))
        inputs[m.group(1)] = names
HPS = set('clk_sys HPS_BUS joystick_0 joystick_1 video_rotated ps2_key buttons gamma_bus forced_scandoubler direct_video status status_menumask ioctl_download ioctl_index ioctl_wr ioctl_addr ioctl_dout ioctl_wait ioctl_upload ioctl_upload_req ioctl_upload_index ioctl_din'.split())
seen = 0
for l in open(sys.argv[1]):
    m = re.match(r"%Warning-PINMISSING: ([^:]+):(\d+):\d+: .*pin: '(\w+)'", l)
    if not m or not re.match(r'(MadMotor\.sv|rtl/|donors/|de25/rtl/)', m.group(1)): continue
    seen += 1
    text = open(m.group(1), encoding='latin-1').read().split('\n')
    n = int(m.group(2)) - 1
    while n >= 0 and not any(re.match(r'\s*%s\b' % k, text[n]) for k in inputs): n -= 1
    mod = re.match(r'\s*(\w+)', text[n]).group(1)
    pin = m.group(3)
    if pin in (HPS if mod == 'hps_io' else inputs[mod]): print('%s: %s has no %s' % (m.group(1), mod, pin))
if seen < 10 or 'clk' not in inputs['madmotor_main']: print('the missing-pin check read nothing')
PYEOF
own="$own$(python3 -B -I "$O/pins.py" "$O/lint.log" "$O/files")"
AT=$(grep -n "madmotor_reset platform_reset" MadMotor.sv | cut -d: -f1)
{ cat "$O/lint.log"; echo "%Warning-PINMISSING: MadMotor.sv:${AT}:24: Instance has missing pin: 'async_reset'"; } > "$O/pins.log"
[ "$(python3 -B -I "$O/pins.py" "$O/pins.log" "$O/files")" = "MadMotor.sv: madmotor_reset has no async_reset" ] || { echo "FAIL control not seen: a missing input"; fail=1; }
grep -q '%Warning' "$O/lint.log" || { echo "FAIL madmotor_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL madmotor_top verilator:"; printf "%s\n" "$bad" | head -30; fail=1; }
[ -z "$own" ] || { echo "FAIL madmotor_top, the core's files:"; printf "%s\n" "$own" | head -30; fail=1; }
slang slang "$O/files"
grep -q 'slang\|SLANG' "$O/slang.log" || { echo "FAIL madmotor_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E "$SL" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL madmotor_top slang:"; printf "%s\n" "$bad" | head -30; fail=1; }
cp ./*.hex ./*.mem donors/bandit-audio/*/*.uc "$O/"      # yosys reads them from where it runs
drive drive "$O/files"
grep -q 'Executing CHECK pass' "$O/drive.log" && grep -q 'Executing OPT_CLEAN pass' "$O/drive.log" || { echo "FAIL madmotor_top: yosys did not elaborate emu"; grep ERROR "$O/drive.log" | head; fail=1; }
# allowed: Hq2x's mono, left open by sys/scandoubler.v (its input is not used); stype, a variable inside fx68kAlu's case that has no value in the arms that do not use it
EXT="^Warning: Wire madmotor_video_mixer.*sd[.]Hq2x[.]mono is used but has no driver"
# and the bits of EXT_BUS that hps_io only reads: the wrapper ties them to 0, and yosys counts an inout port as a driver
EXT="$EXT|^Warning: Driver-driver conflict for .extension [[]([0-9]|1[0-5]|32)[]] between cell parser.EXT_BUS and constant 1'0 "
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|Driver-driver conflict)' "$O/drive.log" | grep -vE "$EXT" || true)
bad="$bad$(awk '/^Warning: found logic loop/{if(l)print l; l=$0} /rowDecoder[.].*[.]stype/{l=""} /^(Checking|Found)/{if(l)print l; l=""}' "$O/drive.log")"
[ -z "$bad" ] || { echo "FAIL madmotor_top drivers:"; printf "%s\n" "$bad" | head -30; fail=1; }
# the controls, on copies under $O/ctl
mkdir -p "$O/ctl"
sed 's/^wire reset_sys;/&wire ctl_early = ctl_late; wire ctl_late = reset_sys;/' MadMotor.sv > "$O/ctl/MadMotor.sv"
sed 's/^endmodule/wire ctl_u, ctl_v = ctl_u; wire [3:0] ctl_n = {8{ctl_v}}; reg ctl_l; assign ctl_i = ctl_v;\
always @* if (ctl_v) ctl_l = ctl_n[0];\
wire ctl_m; assign ctl_m = ctl_v; assign ctl_m = ctl_l;\
wire [1:0] ctl_x; assign ctl_x = {ctl_x[0], ~ctl_x[1]};\
endmodule/' rtl/audio/madmotor_frac_ce.sv > "$O/ctl/madmotor_frac_ce.sv"
sed "s|^MadMotor.sv\$|$O/ctl/MadMotor.sv|" "$O/files" > "$O/files_s"
sed "s|^rtl/audio/madmotor_frac_ce.sv\$|$O/ctl/madmotor_frac_ce.sv|" "$O/files" > "$O/files_v"
slang ctl_slang "$O/files_s"; vlint ctl_lint "$O/files_v"; drive ctl_drive "$O/files_v"
seen() { if sed "s|[^ ]*madmotor_top/ctl/|ctl/|" "$O/$1.log" | grep -qE "$2"; then echo "ok   control: $3"; else echo "FAIL control not seen: $3"; fail=1; fi; }
seen ctl_slang "$SL.*ctl_late" "slang, a use before its declaration"
for w in UNDRIVEN:ctl_u WIDTHTRUNC: IMPLICIT:ctl_i LATCH:ctl_l; do
	seen ctl_lint "^%Warning-${w%%:*}: ctl/madmotor_frac_ce.sv.*${w#*:}" "verilator, ${w%%:*}"
done
seen ctl_drive "^Warning: (multiple conflicting drivers|Driver-driver conflict) for .*ctl_m" "yosys, two drivers"
seen ctl_drive "^Warning: Wire .*ctl_u.* is used but has no driver" "yosys, an undriven net"
seen ctl_drive "^Warning: found logic loop" "yosys, a combinational loop"
[ $fail = 0 ] && echo "madmotor_top: PASS" || { echo "madmotor_top: FAIL"; exit 1; }
